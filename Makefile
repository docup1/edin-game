SHELL := /bin/bash
.DEFAULT_GOAL := up

# Build Linux artifacts on the host. Override with TARGETARCH=amd64 or arm64.
TARGETARCH ?= $(shell uname -m | sed -e 's/^aarch64$$/arm64/' -e 's/^x86_64$$/amd64/')
WITH_MAIL ?= 0
export TARGETARCH WITH_MAIL

.PHONY: up build init down logs status mail check help

up: init build
	@bash ops/compose-up.sh

build:
	@bash ops/build-native.sh

init:
	@sh ops/init-env.sh

down:
	@docker compose --profile mail down

logs:
	@docker compose logs -f

status:
	@docker compose --profile mail ps

mail:
	@docker compose --profile mail up -d mailpit

check:
	@node --test tests/deploy-config.test.mjs tests/caddy-compose.test.mjs tests/auth-ui-config.test.mjs tests/native-build.test.mjs tests/native-build-flow.test.mjs tests/player-profiles.test.mjs tests/profile-policy.test.mjs
	@node --check ops/run-app.mjs
	@node --check backend/profiles/writer.mjs
	@node --check ops/reset-local-players.mjs
	@for script in ops/build-native.sh ops/compose-up.sh ops/apply-migrations.sh ops/reset-local-data.sh; do bash -n "$$script" || exit; done
	@docker compose config --quiet

help:
	@printf '%s\n' 'make / make up       Build on host and start the stack' \
	  'make build           Build Linux artifacts on the host' \
	  'make up WITH_MAIL=1  Also start Mailpit' \
	  'make mail            Start Mailpit separately' \
	  'make down            Stop containers, keep volumes' \
	  'make status | logs   Inspect the stack' \
	  'make check           Check configuration and scripts' \
	  'TARGETARCH=amd64     Select Linux target (also arm64)'
