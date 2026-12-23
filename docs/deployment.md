# Деплой

GitHub Actions проверяет pull request и собирает Linux AMD64 релиз. После push в `main` Ansible разворачивает проверенный архив на сервере. Ручной запуск workflow на `main` также выполняет деплой.

Игра доступна по https://game.onix.fun. Нативный Caddy принимает HTTPS и проксирует запросы на `127.0.0.1:18443`. PostgreSQL и ZITADEL доступны только внутри Docker. Mailpit используется локально, в production ZITADEL отправляет письма через SMTP REG.RU.

## Секреты GitHub

Каждый секрет содержит одну строку JSON. Значения хранятся в GitHub Actions Secrets и не входят в репозиторий.

- `SSH_CREDENTIALS` содержит `host`, `user`, `private_key` и `known_hosts`. В JSON переводы строк ключа записываются как `\n`. Отпечаток сервера должен быть проверен заранее.
- `SMTP_CREDENTIALS` содержит `user` и `password`. SMTP-хост и TLS заданы в `compose.production.yml`.
- `APP_CREDENTIALS` содержит `POSTGRES_USER`, `POSTGRES_PASSWORD`, `POSTGRES_DB`, `ZITADEL_DB_PASSWORD`, `ZITADEL_MASTERKEY`, `ZITADEL_ADMIN_PASSWORD`, `AUTH_UI_SESSION_SECRET` и `CADDY_AUTH_SECRET`.

Для новой установки можно сгенерировать ключи приложения и сразу передать их GitHub.

```sh
python3 ops/generate-app-credentials.py | gh secret set APP_CREDENTIALS
```

Для существующей установки сохраняйте исходные ключи. Замена паролей БД или master key требует отдельной процедуры ротации. Ansible прерывает деплой при несовпадении этих значений. SMTP можно обновить заменой соответствующего секрета.

## Сервер

Нужны Docker Compose с поддержкой `!override` и `!reset`, Python 3, curl, пользователь с доступом к Docker и SSH. В текущем inventory каталог установки задан как `/home/docup/edin-game`. Нативный Caddy должен импортировать `/etc/caddy/Caddyfile.d/*.caddyfile`.

Первичная установка маршрута Caddy выполняется отдельно с правами администратора. Убедитесь, что DNS игры указывает на сервер, и запустите

```sh
export SSH_HOST=system.onix.fun SSH_USER=docup
ansible-playbook -i ansible/inventory.yml ansible/bootstrap-caddy.yml \
  --private-key /path/to/deploy-key --ask-become-pass
```

Playbook проверяет полную конфигурацию Caddy перед перезагрузкой. При ошибке он восстанавливает прежний фрагмент. Обычный деплой выполняется без sudo и не меняет конфигурацию нативного Caddy.

## Миграции

Новые SQL-файлы добавляйте в `migrations/` с возрастающей версией. После изменения пересчитайте контрольные суммы и проверьте миграции.

```sh
atlas migrate hash --dir file://migrations
atlas migrate validate --dir file://migrations
```

CI проверяет применение к PostgreSQL 17 и повторный запуск. При деплое Atlas применяет ожидающие миграции до перезапуска приложения. Старые файлы `init.sql` и `db/` сохранены для истории и отдельных тестов. Каталог `migrations/` служит источником миграций.

Для уже заполненной игровой БД без истории Atlas сначала сделайте резервную копию и сравните схему и необходимые данные с начальной миграцией. После проверки оператор может явно отметить начальную версию.

```sh
EDIN_ATLAS_BASELINE=20261223000000 bash ops/apply-migrations.sh
```

Команда подходит для локального Compose. В production дополнительно задайте `EDIN_SHARED_DIR` в соответствии с каталогом `shared`. Автоматическое принятие непроверенной схемы отключено.

При сбое запуска Ansible возвращает предыдущую версию приложения, если она есть. Миграции БД автоматически не откатываются. Изменения схемы должны оставаться совместимыми с предыдущей версией приложения. Перед изменениями данных делайте резервные копии PostgreSQL и томов ZITADEL и аватаров.
