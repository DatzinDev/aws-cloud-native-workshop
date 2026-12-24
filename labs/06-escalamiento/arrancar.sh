#!/usr/bin/env bash
# Starts IT Tickets on a new instance. The Auto Scaling group runs it from user data, as root.
# The server keeps nothing of its own: its whole configuration is one secret.
# Usage: arrancar.sh <secret-id>
set -euo pipefail
cd "$(dirname "$0")/../.."

./labs/01-ec2/instalar-docker.sh
umask 077
aws secretsmanager get-secret-value --secret-id "$1" --query SecretString --output text > .env
docker compose up --build -d
