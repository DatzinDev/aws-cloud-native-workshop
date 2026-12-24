#!/usr/bin/env bash
# Creates .env in the repository root with random credentials. Never overwrites an existing file.
set -euo pipefail
cd "$(dirname "$0")/../.."

if [ -e .env ]; then
  echo ".env ya existe; no se modificó."
  exit 0
fi

umask 077
sed -e "s/^POSTGRES_PASSWORD=.*/POSTGRES_PASSWORD=$(openssl rand -hex 16)/" \
    -e "s/^RABBITMQ_PASSWORD=.*/RABBITMQ_PASSWORD=$(openssl rand -hex 16)/" \
    -e "s/^JWT_SECRET=.*/JWT_SECRET=$(openssl rand -hex 32)/" \
    -e "s/^DEMO_USER_PASSWORD=.*/DEMO_USER_PASSWORD=$(openssl rand -hex 6)/" \
    -e "s/^DEMO_IT_PASSWORD=.*/DEMO_IT_PASSWORD=$(openssl rand -hex 6)/" \
    .env.example > .env
echo ".env creado con credenciales nuevas."
