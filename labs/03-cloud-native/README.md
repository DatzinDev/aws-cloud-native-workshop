# 03 · Aplicaciones cloud native

**Objetivo:** sustituir el servidor por contenedores administrados, con HTTPS y un servicio de identidad.

```text
Navegador ──► CloudFront ──► ALB ──► ECS Fargate ──► RDS
    │          (HTTPS)               │ task role
    │                                └──► S3 y Secrets Manager
    └──► Cognito (inicio de sesión)
```

| Bloque | Tiempo |
|---|---|
| Conceptos | 15 min |
| [Consola](#consola) | 65 min, incluida la publicación de la imagen por CLI |
| [AWS CLI](#aws-cli) | 15 min |
| [Terraform](#terraform) | 20 min |
| [Comprobación](#comprobación) | 5 min |

## Antes de empezar

- [Sesión 2](../02-managed-services/) funcionando, con RDS en estado **Available**.
- Docker encendido en tu equipo y el repositorio actualizado con `git pull`.
- Región **`us-east-1`**.
- Un documento de texto para anotar valores: hoy cada paso usa datos del anterior.

## Consola

### 1. ECR: publicar la imagen (10 min)

**ECR → Private repositories → Create repository**: nombre `it-tickets`. Copia su URI.

En tu equipo, desde la raíz del repositorio:

```bash
IMAGE_URI=<URI_DEL_REPOSITORIO>

aws ecr get-login-password | docker login --username AWS --password-stdin "${IMAGE_URI%%/*}"
docker build --platform linux/amd64 -t it-tickets:lab .
docker tag it-tickets:lab "$IMAGE_URI:lab"
docker push "$IMAGE_URI:lab"
```

`--platform` es necesario en equipos ARM, como los Mac con Apple Silicon: la tarea usa x86. Mientras sube, sigue con el paso 2 en la consola.

### 2. Load balancer (12 min)

**Security groups** (EC2 → Security Groups), ambos en `it-tickets-vpc`:

| Nombre | Inbound rule |
|---|---|
| `it-tickets-alb` | HTTP (80), origen: prefix list **`com.amazonaws.global.cloudfront.origin-facing`** |
| `it-tickets-task` | Custom TCP 8000, origen: security group `it-tickets-alb` |

Agrega a `it-tickets-db` otra regla: PostgreSQL (5432) con origen `it-tickets-task`.

Cada capa acepta solo a la anterior: CloudFront → ALB → tarea → base de datos.

**Target group** (EC2 → Target Groups → Create):

| Campo | Valor |
|---|---|
| Target type | **IP addresses** |
| Name | `it-tickets` |
| Protocol / Port | HTTP / **8000** |
| VPC | `it-tickets-vpc` |
| Health check path | `/api/health` |

Créalo sin registrar destinos: ECS lo hará.

**Load balancer** (EC2 → Load Balancers → Create → Application Load Balancer):

| Campo | Valor |
|---|---|
| Name | `it-tickets` |
| Scheme | Internet-facing |
| Mappings | Las dos zonas, con las subnets **públicas** |
| Security group | Solo `it-tickets-alb` |
| Listener | HTTP 80 → `it-tickets` |

### 3. CloudFront y Cognito (18 min)

**CloudFront → Create distribution**. Si la consola pide elegir un plan de precios, usa el de pago por uso.

| Campo | Valor |
|---|---|
| Origin | El load balancer `it-tickets` |
| Origin protocol | **HTTP only** |
| Viewer protocol policy | Redirect HTTP to HTTPS |
| Allowed HTTP methods | GET, HEAD, OPTIONS, PUT, POST, PATCH, DELETE |
| Cache policy | **CachingDisabled** |
| Origin request policy | **AllViewer** |
| WAF | Desactivado para el laboratorio (tiene costo) |

La API devuelve datos privados: no deben guardarse en caché y necesita recibir `Authorization`. Anota el dominio, `https://<ID>.cloudfront.net`. Tarda unos minutos en desplegarse; continúa.

**Cognito → User pools → Create user pool**:

| Campo | Valor |
|---|---|
| Application type | **Single-page application (SPA)** |
| Name | `it-tickets` |
| Sign-in identifiers | Email |
| Self-registration | **Desactivado** |
| Required attributes | `email` |
| Return URL | `https://<ID>.cloudfront.net/`, con la barra final |

Después, dentro del user pool:

1. **App clients → `it-tickets` → Login pages → Edit**: agrega la misma URL en **Allowed sign-out URLs** y deja los scopes `openid` y `email`.
2. **Groups**: crea `User` e `IT`, respetando las mayúsculas.
3. Anota estos valores:

| Variable | Dónde está |
|---|---|
| `COGNITO_ISSUER` | Overview → *Token signing key URL*, **sin** `/.well-known/jwks.json` |
| `COGNITO_CLIENT_ID` | App clients |
| `COGNITO_DOMAIN` | Branding → Domain, con `https://` y sin barra final |

Crea los usuarios de prueba desde tu equipo. `read -s` evita que la contraseña quede en el historial; usa al menos 8 caracteres con mayúsculas, minúsculas, números y símbolos:

```bash
POOL=<USER_POOL_ID>
read -rs PASSWORD

for item in user@example.com:User it@example.com:IT; do
  email=${item%%:*}
  aws cognito-idp admin-create-user --user-pool-id "$POOL" --username "$email" \
    --user-attributes Name=email,Value="$email" Name=email_verified,Value=true \
    --message-action SUPPRESS
  aws cognito-idp admin-set-user-password --user-pool-id "$POOL" --username "$email" \
    --password "$PASSWORD" --permanent
  aws cognito-idp admin-add-user-to-group --user-pool-id "$POOL" --username "$email" \
    --group-name "${item##*:}"
done
```

Usamos los mismos correos de antes: en el primer inicio de sesión, la aplicación vincula cada usuario de Cognito con sus tickets.

### 4. Task definition (10 min)

**Permisos.** IAM → Roles → Create role → AWS service → **Elastic Container Service → Elastic Container Service Task**. Nómbralo `it-tickets-task` y agrégale una política en línea idéntica a `it-tickets-data`, la de la [sesión 2](../02-managed-services/#4-permisos-del-rol-10-min).

**Logs.** CloudWatch → Log groups → Create: `/ecs/it-tickets`, con retención de 1 semana.

**ECS → Task definitions → Create new task definition**:

| Campo | Valor |
|---|---|
| Family | `it-tickets` |
| Launch type | AWS Fargate, Linux/**X86_64** |
| CPU / Memory | 0.25 vCPU / 0.5 GB |
| **Task role** | `it-tickets-task` |
| **Task execution role** | `ecsTaskExecutionRole`; deja que la consola lo cree si no existe |
| Container name | `app` |
| Image URI | `<URI_DEL_REPOSITORIO>:lab` |
| Container port | 8000 |
| Log group | `/ecs/it-tickets` |

Variables de entorno:

| Variable | Valor |
|---|---|
| `AWS_DEFAULT_REGION` | `us-east-1` |
| `DB_HOST` | Endpoint de RDS |
| `DB_NAME` | `tickets` |
| `DB_SECRET_ARN` | ARN del secreto |
| `PGSSLMODE` | `require` |
| `S3_BUCKET` | Nombre del bucket |
| `COGNITO_ISSUER`, `COGNITO_CLIENT_ID`, `COGNITO_DOMAIN` | Los valores del paso 3 |

> **Dos roles distintos.** El *execution role* lo usa ECS para descargar la imagen y escribir logs. El *task role* lo usa nuestro código para llegar a S3 y al secreto.

Ya no hay contraseñas en la configuración: solo el ARN del secreto.

### 5. Servicio (8 min)

**ECS → Clusters → Create cluster**: `it-tickets`, con Fargate. Dentro, **Services → Create**:

| Campo | Valor |
|---|---|
| Launch type | Fargate |
| Task definition | `it-tickets`, última revisión |
| Service name / Desired tasks | `it-tickets` / 1 |
| VPC / Subnets | `it-tickets-vpc` / las dos **públicas** |
| Security group | Solo `it-tickets-task` |
| Public IP | **Turned on** |
| Load balancing | Application Load Balancer existente `it-tickets`, listener 80, target group `it-tickets` |

La IP pública permite a la tarea **salir** hacia ECR y Secrets Manager sin pagar un NAT gateway. Nadie puede entrar por ella: su security group solo acepta al ALB. En producción usarías subnets privadas.

Observa **Events** y luego **EC2 → Target Groups → `it-tickets`**. `RUNNING` significa que el contenedor arrancó; **`Healthy`, que la aplicación responde**.

### 6. Prueba (7 min)

Abre `https://<ID>.cloudfront.net`:

1. Inicia sesión como `user@example.com`. El ticket de las sesiones anteriores debe seguir ahí.
2. Crea un ticket con adjunto. Sal, entra como `it@example.com` y resuélvelo.
3. Detén la tarea en **ECS → Tasks → Stop**. El servicio crea otra y los datos siguen intactos.

Si CloudFront aún está desplegándose, comprueba que el target esté `Healthy` y sigue el inicio de sesión en la pantalla del instructor. No puedes abrir el ALB directamente: solo acepta a CloudFront.

> **ECS Express Mode** crea el servicio, el balanceador y la URL en un solo paso. Aquí los creamos por separado para entender cada pieza.

## AWS CLI

```bash
aws ecr describe-images --repository-name it-tickets \
  --query 'imageDetails[].{Tags:imageTags,Subida:imagePushedAt}' --output table

aws ecs describe-services --cluster it-tickets --services it-tickets \
  --query 'services[].{Deseadas:desiredCount,Activas:runningCount,Evento:events[0].message}'

aws logs tail /ecs/it-tickets --since 10m
```

Publica otra versión sin tocar servidores: sube una imagen con otro tag, crea una **nueva revisión** de la task definition y actualiza el servicio. Si solo reemplazas el tag `lab`, fuerza el despliegue:

```bash
aws ecs update-service --cluster it-tickets --service it-tickets --force-new-deployment
```

## Terraform

[`terraform/`](terraform/) crea esta sesión sobre las capas 1 y 2. En clase la muestra el instructor ya aplicada.

| Archivo | Contenido |
|---|---|
| `ecs.tf` | ECR, los dos roles, task definition y servicio |
| `web.tf` | ALB y CloudFront |
| `cognito.tf` | User pool, grupos, dominio y cliente |

Fíjate en cómo se conectan los recursos: la task definition usa el ID del cliente de Cognito, que usa el dominio de CloudFront, que usa el ALB. Terraform deduce ese orden; a mano lo seguiste tú.

Los usuarios de prueba no están en el código: su contraseña quedaría guardada en el estado.

## Comprobación

- [ ] La imagen `lab` está en ECR.
- [ ] La tarea está `RUNNING` y el target, `Healthy`.
- [ ] User e IT inician sesión con Cognito y tienen permisos distintos.
- [ ] El ticket de las sesiones anteriores sigue visible.
- [ ] Todo funciona con la instancia EC2 detenida.

## Al terminar la sesión

Cuando todo funcione, elimina la instancia EC2 `it-tickets` (**Terminate**) y quita de `it-tickets-db` la regla de `it-tickets-app`. Los datos ya están en RDS y S3.

**Conserva** el resto para la sesión 4. El ALB, Fargate, RDS y las IP públicas cobran por hora. Para pausar entre sesiones, pon **Desired tasks** en 0 y detén RDS; el ALB sigue cobrando.

### Si no vas a continuar el taller

Elimina en este orden: servicio y clúster de ECS, ALB y target group, distribución de CloudFront (primero **Disable**), user pool, repositorio de ECR, log group, security groups `it-tickets-task` e `it-tickets-alb`, y el rol `it-tickets-task`. Después sigue la limpieza de la [sesión 2](../02-managed-services/#si-no-vas-a-continuar-el-taller).

### Si perdiste esta sesión

Con las capas 1 y 2 aplicadas con Terraform:

```bash
cd labs/03-cloud-native/terraform
terraform init
terraform apply
IMAGE_URI=$(terraform output -raw repository_url)
```

Publica la imagen con los comandos del paso 1, sin cambiar `IMAGE_URI`, desde la raíz del repositorio. ECS reintenta hasta encontrarla. Crea los usuarios del paso 3 con `terraform output -raw user_pool_id` y abre `terraform output -raw app_url`.

Para eliminar todo, ejecuta `terraform destroy` en orden inverso: sesión 3, 2 y 1.

## Problemas frecuentes

| Síntoma | Causa y solución |
|---|---|
| `CannotPullContainerError` | Revisa el URI y el tag. Si son correctos, falta **Public IP** o la subnet no es pública. |
| `exec format error` | La imagen es ARM. Repite el build con `--platform linux/amd64`. |
| La tarea se detiene al arrancar | Lee sus logs. `AccessDenied`: política del **task role**. `timeout` hacia la base: regla 5432 de `it-tickets-db`. |
| `ResourceInitializationError` con logs | El log group no existe o el nombre no coincide. |
| Target `Unhealthy` | El target group debe usar el puerto 8000 y la ruta `/api/health`. |
| CloudFront: error 502 o 504 | El origen debe ser **HTTP only** y el ALB aceptar la prefix list en el puerto 80. |
| No se puede agregar la prefix list | Cuenta como 55 reglas. Usa un security group sin otras reglas. |
| Cognito: `redirect_mismatch` | La Return URL debe coincidir exactamente, incluida la barra final. |
| Cognito: página de login no disponible | Asigna un estilo al cliente en **Branding → Managed login**. |
| `Tu usuario no pertenece al grupo User ni IT` | Agrégalo al grupo y vuelve a iniciar sesión: los grupos van dentro del token. |
| `Cognito no devolvió un correo verificado` | Falta el scope `email` o el atributo `email_verified`. |

**Límites del laboratorio.** Entre CloudFront y el ALB el tráfico va por HTTP: cifrarlo requiere un dominio propio y un certificado. La prefix list admite cualquier distribución de CloudFront, no solo la tuya. Una sola tarea no ofrece alta disponibilidad.

**Referencias:** [Task definitions](https://docs.aws.amazon.com/AmazonECS/latest/developerguide/task_definition_parameters.html) · [PKCE en Cognito](https://docs.aws.amazon.com/cognito/latest/developerguide/using-pkce-in-authorization-code.html) · [Verificar tokens](https://docs.aws.amazon.com/cognito/latest/developerguide/amazon-cognito-user-pools-using-tokens-verifying-a-jwt.html) · [CloudFront y ALB](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/restrict-access-to-load-balancer.html)
