#!/usr/bin/env bash
# Copies the monolith's data to RDS and S3. The local volumes are never modified.
# Run it on the EC2 instance, with DB_HOST, DB_SECRET_ARN and S3_BUCKET in .env.
set -euo pipefail
cd "$(dirname "$0")/../.."
set -a; . ./.env; set +a
: "${DB_HOST:?Agrega DB_HOST a .env}" "${DB_SECRET_ARN:?Agrega DB_SECRET_ARN a .env}" "${S3_BUCKET:?Agrega S3_BUCKET a .env}"
export AWS_DEFAULT_REGION=${AWS_DEFAULT_REGION:-us-east-1}

secret=$(aws secretsmanager get-secret-value --secret-id "$DB_SECRET_ARN" --query SecretString --output text)
RDS_USER=$(python3 -c 'import json,sys; print(json.load(sys.stdin)["username"])' <<<"$secret")
PGPASSWORD=$(python3 -c 'import json,sys; print(json.load(sys.stdin)["password"])' <<<"$secret")
export PGPASSWORD
rds="host=$DB_HOST user=$RDS_USER dbname=$POSTGRES_DB sslmode=require"
count="select (select count(*) from tickets), (select count(*) from comments), (select count(*) from attachments)"

echo "1/3 Deteniendo lo que escribe en la base para que no cambien los datos..."
docker compose stop app worker cron
docker compose up -d --wait db

echo "2/3 Copiando la base a RDS..."
# One transaction: if anything fails, or the tables already exist, RDS stays as it was.
docker compose exec -T db pg_dump -U "$POSTGRES_USER" -Fc "$POSTGRES_DB" |
  docker compose exec -T -e PGPASSWORD db pg_restore -d "$rds" --no-owner --no-privileges --single-transaction --exit-on-error

echo "3/3 Copiando los adjuntos a S3..."
files=$(mktemp -d)
trap 'rm -rf "$files"' EXIT
docker compose cp app:/data/uploads/. "$files"
aws s3 cp "$files" "s3://$S3_BUCKET/attachments/" --recursive --only-show-errors

echo "Tickets | comentarios | adjuntos"
echo "Local: $(docker compose exec -T db psql -U "$POSTGRES_USER" -d "$POSTGRES_DB" -Atc "$count")"
echo "RDS:   $(docker compose exec -T -e PGPASSWORD db psql "$rds" -Atc "$count")"
echo "Archivos copiados a S3: $(find "$files" -type f | wc -l)"
