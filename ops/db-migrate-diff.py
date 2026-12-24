#!/usr/bin/env python3
"""Generate an Atlas migration plus PostgreSQL function, trigger and seed changes."""

import argparse
import hashlib
import json
import os
import pathlib
import re
import shutil
import subprocess
import tempfile
import time
import uuid

ROOT = pathlib.Path(__file__).resolve().parents[1]
DB = ROOT / 'db'


def run(args, *, data=None, capture=True):
    result = subprocess.run(args, input=data, text=True, check=True,
                            stdout=subprocess.PIPE if capture else None,
                            stderr=subprocess.PIPE if capture else None)
    return result.stdout or ''


def quote_ident(value):
    return '"' + value.replace('"', '""') + '"'


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('name', help='Migration name, for example add_game_mode')
    parser.add_argument('--check', action='store_true', help='Fail if sources need a migration')
    args = parser.parse_args()
    if not re.fullmatch(r'[a-z][a-z0-9_]*', args.name):
        parser.error('Use a lowercase SQL file name with underscores')
    arch = {'arm64': 'arm64', 'aarch64': 'arm64', 'x86_64': 'amd64', 'AMD64': 'amd64'}.get(os.uname().machine)
    if not arch:
        raise SystemExit('Unsupported architecture')
    atlas = ROOT / '.build/tools' / ('atlas-' + arch)
    if not atlas.exists():
        run(['bash', str(ROOT / 'ops/install-atlas.sh'), arch], capture=False)
    container = 'edin-db-diff-' + uuid.uuid4().hex[:12]
    password = uuid.uuid4().hex

    def sql(database, text):
        return run(['docker', 'exec', '-i', container, 'psql', '-X', '-qAt', '-v',
                    'ON_ERROR_STOP=1', '-U', 'postgres', '-d', database], data=text).strip()

    def atlas_command(arguments, mounts=()):
        command = ['docker', 'run', '--rm', '--network', 'container:' + container,
                   '-v', str(atlas) + ':/atlas:ro', '-v', str(ROOT) + ':/work:ro']
        for source, target in mounts:
            command += ['-v', str(source) + ':' + target]
        return run(command + ['--entrypoint', '/atlas', 'postgres:17-alpine', *arguments])

    def catalog(database):
        functions = json.loads(sql(database, """
            SET search_path = public, pg_catalog;
            SELECT COALESCE(json_agg(x ORDER BY x.key), '[]') FROM (
                SELECT n.nspname || '.' || p.proname || '(' || pg_get_function_identity_arguments(p.oid) || ')' AS key,
                       pg_get_functiondef(p.oid) AS definition,
                       pg_get_function_result(p.oid) AS result, p.prokind AS kind
                FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
                WHERE n.nspname='public' AND p.prokind IN ('f','p')
                  AND NOT EXISTS (SELECT 1 FROM pg_depend d WHERE d.classid='pg_proc'::regclass
                      AND d.objid=p.oid AND d.refclassid='pg_extension'::regclass AND d.deptype='e')
            ) x;
        """))
        triggers = json.loads(sql(database, """
            SET search_path = public, pg_catalog;
            SELECT COALESCE(json_agg(x ORDER BY x.key), '[]') FROM (
                SELECT n.nspname || '.' || c.relname || '.' || t.tgname AS key,
                       n.nspname AS schema, c.relname AS table_name, t.tgname AS name,
                       pn.nspname || '.' || p.proname || '(' || pg_get_function_identity_arguments(p.oid) || ')' AS function_key,
                       pg_get_triggerdef(t.oid) AS definition
                FROM pg_trigger t JOIN pg_class c ON c.oid=t.tgrelid
                JOIN pg_namespace n ON n.oid=c.relnamespace JOIN pg_proc p ON p.oid=t.tgfoid
                JOIN pg_namespace pn ON pn.oid=p.pronamespace
                WHERE n.nspname='public' AND NOT t.tgisinternal
            ) x;
        """))
        return ({x['key']: x for x in functions}, {x['key']: x for x in triggers})

    try:
        run(['docker', 'run', '--detach', '--rm', '--name', container, '-e',
             'POSTGRES_PASSWORD=' + password, 'postgres:17-alpine'])
        for _ in range(60):
            ready = subprocess.run(['docker', 'exec', container, 'pg_isready', '-h', '127.0.0.1', '-U', 'postgres'],
                                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            if ready.returncode == 0:
                break
            time.sleep(0.5)
        else:
            raise RuntimeError('PostgreSQL did not start')
        for database in ('current_state', 'desired_state', 'atlas_dev'):
            run(['docker', 'exec', container, 'createdb', '-U', 'postgres', database])
        url = lambda database: f'postgres://postgres:{password}@127.0.0.1:5432/{database}?sslmode=disable&search_path=public'

        with tempfile.TemporaryDirectory(prefix='edin-db-migrations-') as tmp:
            staging = pathlib.Path(tmp) / 'migrations'
            shutil.copytree(DB / 'migrations', staging)
            mount = [(staging, '/migrations')]
            atlas_command(['migrate', 'apply', '--dir', 'file:///migrations', '--url', url('current_state'), '--skip-report'], mount)
            source = [DB / 'schema.sql', *sorted((DB / 'functions').glob('*.sql')),
                      *sorted((DB / 'data').glob('*.sql'))]
            sql('desired_state', '\n\n'.join(path.read_text() for path in source))
            current_functions, current_triggers = catalog('current_state')
            desired_functions, desired_triggers = catalog('desired_state')
            before = {p.name for p in staging.glob('*.sql')}
            # Atlas Community does not diff extensions or standalone sequences.
            # Keep those objects in the full schema and manage changes explicitly.
            atlas_source = pathlib.Path(tmp) / 'atlas-schema.sql'
            schema_sql = (DB / 'schema.sql').read_text()
            schema_sql = re.sub(r'^CREATE EXTENSION .*?;\s*', '', schema_sql, flags=re.M)
            schema_sql = re.sub(r'^CREATE SEQUENCE .*?;\s*', '', schema_sql, flags=re.M)
            atlas_source.write_text(schema_sql)
            atlas_command(['migrate', 'diff', args.name, '--dir', 'file:///migrations',
                           '--to', 'file:///atlas-schema.sql', '--dev-url', url('atlas_dev')],
                          [*mount, (atlas_source, '/atlas-schema.sql')])
            generated = [p for p in staging.glob('*.sql') if p.name not in before]
            if len(generated) > 1:
                raise RuntimeError('Atlas generated multiple migrations')

            removed = set(current_functions) - set(desired_functions)
            replaced = {k for k in current_functions.keys() & desired_functions.keys()
                        if current_functions[k]['result'] != desired_functions[k]['result']}
            drop_functions = removed | replaced
            drop_triggers = {k for k, v in current_triggers.items()
                             if k not in desired_triggers or v['definition'] != desired_triggers[k]['definition']
                             or v['function_key'] in drop_functions}
            statements = []
            for key in sorted(drop_triggers):
                t = current_triggers[key]
                statements.append(f'DROP TRIGGER {quote_ident(t["name"])} ON {quote_ident(t["schema"])}.{quote_ident(t["table_name"])};')
            for key in sorted(drop_functions):
                kind = 'PROCEDURE' if current_functions[key]['kind'] == 'p' else 'FUNCTION'
                statements.append(f'DROP {kind} {key};')
            for key, function in sorted(desired_functions.items()):
                if key not in current_functions or key in replaced or function['definition'] != current_functions[key]['definition']:
                    statements.append(function['definition'].rstrip(';\n') + ';')
            for key, trigger in sorted(desired_triggers.items()):
                if key not in current_triggers or key in drop_triggers:
                    statements.append(trigger['definition'].rstrip(';\n') + ';')

            digest = hashlib.sha256()
            data_files = sorted((DB / 'data').glob('*.sql'))
            for path in data_files:
                digest.update(path.name.encode() + b'\0' + path.read_bytes())
            data_hash = digest.hexdigest()
            markers = re.findall(r'^-- db-data-sha256: ([0-9a-f]{64})$',
                                 '\n'.join(p.read_text() for p in sorted(staging.glob('*.sql'))), re.M)
            if not markers or markers[-1] != data_hash:
                statements += ['-- db-data-sha256: ' + data_hash, *[p.read_text().strip() for p in data_files]]

            if not generated and not statements:
                print('No changes to generate')
                return
            if not generated:
                atlas_command(['migrate', 'new', args.name, '--dir', 'file:///migrations'], mount)
                generated = [p for p in staging.glob('*.sql') if p.name not in before]
            migration = generated[0]
            if statements:
                # Functions and seed data follow the table changes produced by Atlas.
                with migration.open('a') as output:
                    output.write('\nSET check_function_bodies = false;\n\n' + '\n\n'.join(statements) + '\nRESET check_function_bodies;\n')
            atlas_command(['migrate', 'hash', '--dir', 'file:///migrations'], mount)
            atlas_command(['migrate', 'apply', '--dir', 'file:///migrations', '--url', url('current_state'), '--skip-report'], mount)
            if args.check:
                raise SystemExit('Database sources differ from migrations. Run ops/db-migrate-diff.py NAME.')
            shutil.copy2(migration, DB / 'migrations' / migration.name)
            shutil.copy2(staging / 'atlas.sum', DB / 'migrations/atlas.sum')
            print('Created db/migrations/' + migration.name)
    except subprocess.CalledProcessError as error:
        raise SystemExit(error.stderr or str(error)) from error
    finally:
        subprocess.run(['docker', 'rm', '--force', container], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


if __name__ == '__main__':
    main()
