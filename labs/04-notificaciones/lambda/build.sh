#!/usr/bin/env bash
# Prepares the folder that becomes a Lambda zip: the app package, its libraries and the given handlers.
# Usage: build.sh <output-folder> <handler.py>...
set -euo pipefail

repo=$(cd "$(dirname "$0")/../../.." && pwd)
out=$1
shift
mkdir -p "$out"

# Lambda runs Linux x86_64 with Python 3.13, whatever your computer is: install inside that same system.
# boto3 is already in the Lambda runtime; FastAPI is not needed outside the web server.
grep -E '^(sqlalchemy|psycopg|pika|redis)' "$repo/backend/requirements.txt" > "$out/requirements.txt"
docker run --rm --platform linux/amd64 --user "$(id -u):$(id -g)" -e HOME=/tmp \
  -v "$(cd "$out" && pwd):/out" python:3.13-slim \
  pip install --quiet --disable-pip-version-check --no-cache-dir --upgrade --target /out -r /out/requirements.txt

cp -r "$repo/backend/app" "$out/"
cp "$@" "$out/"
echo "Listo: $out"
