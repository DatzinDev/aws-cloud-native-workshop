#!/usr/bin/env bash
# Runs the User/IT flow against a running IT Tickets and stops at the first failure.
# It only uses the public API, so it works the same on your laptop, on EC2 and behind a load balancer.
# From stage 09 the login is Cognito's and this script no longer applies.
#
# Usage: ./labs/00-monolito/probar.sh [URL]      default: http://localhost:8080
# The demo passwords come from the environment or from .env in the repository root.
set -euo pipefail

url=${1:-http://localhost:8080}
cd "$(dirname "$0")/../.."
if [ -z "${DEMO_USER_PASSWORD:-}" ] && [ -f .env ]; then
  set -a; . ./.env; set +a
fi
: "${DEMO_USER_PASSWORD:?Define DEMO_USER_PASSWORD o crea .env}" "${DEMO_IT_PASSWORD:?Define DEMO_IT_PASSWORD o crea .env}"

ok() { echo "  ok    $1"; }
fail() { echo "  FALLO $1" >&2; exit 1; }
field() { python3 -c "import json, sys; print(json.load(sys.stdin)$1)"; }
status() { curl -s -o /dev/null -w '%{http_code}' "$@"; }
expect() { [ "$2" = "$3" ] && ok "$1" || fail "$1: se esperaba $2 y llegó $3"; }
login() {
  curl -sf "$url/api/login" -H 'Content-Type: application/json' -d "{\"email\":\"$1\",\"password\":\"$2\"}" | field '["token"]'
}
cache_state() { curl -s -o /dev/null -D - "$url/api/tickets" -H "$1" | tr -d '\r' | awk 'tolower($1) == "x-app-cache:" {print $2}'; }

echo "Probando $url"
expect "La API responde" 200 "$(status "$url/api/health")"
expect "Sin sesión no hay tickets" 401 "$(status "$url/api/tickets")"

user="Authorization: Bearer $(login user@example.com "$DEMO_USER_PASSWORD")" || fail "User no pudo iniciar sesión"
it="Authorization: Bearer $(login it@example.com "$DEMO_IT_PASSWORD")" || fail "IT no pudo iniciar sesión"
ok "User e IT inician sesión"

id=$(curl -sf "$url/api/tickets" -H "$user" -H 'Content-Type: application/json' \
  -d '{"subject":"Prueba automática","description":"Creado por probar.sh"}' | field '["id"]') || fail "User no pudo crear el ticket"
ok "User crea el ticket #$id"
ticket="$url/api/tickets/$id"

evidence=$(mktemp)
trap 'rm -f "$evidence"' EXIT
echo "evidencia del ticket $id" > "$evidence"
expect "User adjunta un archivo" 201 "$(status "$ticket/attachments" -H "$user" -F "file=@$evidence;filename=evidencia.txt")"
file=$(curl -sf "$ticket" -H "$user" | field '["attachments"][0]["id"]')
downloaded=$(curl -sf "$ticket/attachments/$file" -H "$user")
case "$downloaded" in
  '{"url"'*) downloaded=$(curl -sf "$(field '["url"]' <<<"$downloaded")") ;; # With S3 the API returns a signed URL.
esac
expect "El adjunto se descarga igual que se subió" "$(cat "$evidence")" "$downloaded"

expect "User no puede cambiar el estado" 403 \
  "$(status -X PATCH "$ticket" -H "$user" -H 'Content-Type: application/json' -d '{"status":"resolved","priority":"high"}')"
expect "Un ticket inexistente o ajeno responde 404" 404 "$(status "$url/api/tickets/999999999" -H "$user")"

first=$(cache_state "$it")
if [ -n "$first" ]; then
  expect "Caché: la primera lectura de IT tras el cambio va a la base" miss "$first"
  expect "Caché: la segunda lectura sale de la caché" hit "$(cache_state "$it")"
else
  echo "  --    Sin caché configurada: cada lectura va a la base"
fi

curl -sf "$url/api/tickets" -H "$it" | field "" | grep -q "'id': $id," || fail "IT no ve el ticket #$id"
ok "IT ve el ticket de User"
expect "IT comenta" 201 "$(status "$ticket/comments" -H "$it" -H 'Content-Type: application/json' -d '{"body":"Resuelto por probar.sh"}')"
expect "IT resuelve el ticket" 200 \
  "$(status -X PATCH "$ticket" -H "$it" -H 'Content-Type: application/json' -d '{"status":"resolved","priority":"high"}')"
expect "User ve su ticket resuelto" resolved "$(curl -sf "$ticket" -H "$user" | field '["status"]')"
[ -z "$first" ] || expect "Caché: resolver el ticket invalida la lista" miss "$(cache_state "$it")"

echo "Todo correcto. Ticket de prueba: #$id"
