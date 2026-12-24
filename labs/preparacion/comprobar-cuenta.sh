#!/usr/bin/env bash
# Checks that this AWS account can create the resources used in the workshop.
# Creates a load balancer, an ECS cluster and a disabled CloudFront distribution, then deletes them.
set -uo pipefail
export AWS_REGION=us-east-1 AWS_PAGER=""

name="it-tickets-check-$RANDOM"
failed=0 alb="" cluster="" cdn=""

ok()   { echo "OK     $1"; }
fail() { echo "FALLA  $1"; [ -n "${2:-}" ] && echo "       $2"; failed=1; }

cleanup() {
  trap - EXIT
  echo "Eliminando los recursos de prueba..."
  if [ -n "$alb" ]; then
    aws elbv2 delete-load-balancer --load-balancer-arn "$alb" || fail "Borra a mano el balanceador $name"
  fi
  if [ -n "$cluster" ]; then
    aws ecs delete-cluster --cluster "$cluster" >/dev/null || fail "Borra a mano el clúster $name"
  fi
  if [ -n "$cdn" ]; then
    echo "CloudFront tarda unos minutos; no cierres la terminal."
    aws cloudfront wait distribution-deployed --id "$cdn" &&
      etag=$(aws cloudfront get-distribution --id "$cdn" --query ETag --output text) &&
      aws cloudfront delete-distribution --id "$cdn" --if-match "$etag" ||
      fail "Borra a mano la distribución de CloudFront $cdn"
  fi
  echo
  if [ "$failed" = 0 ]; then
    echo "Cuenta lista para el taller."
  else
    echo "Hay puntos por resolver. Consulta la tabla del README."
  fi
  exit "$failed"
}

if ! who=$(aws sts get-caller-identity --query Arn --output text 2>&1); then
  fail "Credenciales" "$who"
  exit 1
fi
case "$who" in
  *:root) fail "Identidad" "Estás usando root. Entra con tu usuario de trabajo." ;;
  *)      ok "Identidad: $who" ;;
esac

plan=$(aws freetier get-account-plan-state --query accountPlanType --output text 2>/dev/null) || plan="no disponible"
echo "INFO   Plan de la cuenta: $plan"

trap cleanup EXIT
trap 'exit 130' INT TERM

subnets=$(aws ec2 describe-subnets --filters Name=default-for-az,Values=true \
  --query 'Subnets[:2].SubnetId' --output text 2>&1)
if [ "$(wc -w <<<"$subnets")" != 2 ] || [[ "$subnets" != subnet-* ]]; then
  fail "Load balancer" "Sin VPC predeterminada con dos subnets; no se pudo probar."
# shellcheck disable=SC2086  # two subnet ids, split on purpose
elif out=$(aws elbv2 create-load-balancer --name "$name" --scheme internal --subnets $subnets \
  --query 'LoadBalancers[0].LoadBalancerArn' --output text 2>&1); then
  alb=$out; ok "Load balancer"
else
  fail "Load balancer" "$out"
fi

if out=$(aws ecs create-cluster --cluster-name "$name" --query cluster.clusterName --output text 2>&1); then
  cluster=$out; ok "ECS"
else
  fail "ECS" "$out"
fi

vcpu=$(aws service-quotas get-service-quota --service-code fargate --quota-code L-3032A538 \
  --query Quota.Value --output text 2>&1)
if [[ "$vcpu" =~ ^[0-9.]+$ ]] && [ "${vcpu%.*}" -ge 1 ]; then
  ok "Fargate: $vcpu vCPU disponibles"
else
  fail "Fargate" "$vcpu"
fi

config=$(cat <<JSON
{"CallerReference": "$name", "Comment": "$name", "Enabled": false,
 "Origins": {"Quantity": 1, "Items": [{"Id": "test", "DomainName": "example.com",
   "CustomOriginConfig": {"HTTPPort": 80, "HTTPSPort": 443, "OriginProtocolPolicy": "https-only"}}]},
 "DefaultCacheBehavior": {"TargetOriginId": "test", "ViewerProtocolPolicy": "redirect-to-https",
   "CachePolicyId": "4135ea2d-6df8-44a3-9df3-4b5a84be39ad"}}
JSON
)
if out=$(aws cloudfront create-distribution --distribution-config "$config" \
  --query Distribution.Id --output text 2>&1); then
  cdn=$out; ok "CloudFront"
else
  fail "CloudFront" "$out"
fi
