# 07 · Contenedores administrados

**Objetivo:** dejar de administrar servidores. Las mismas imágenes pasan de Compose sobre EC2 a un servicio de ECS sobre Fargate.

![Transición 06 → 07](../../docs/presentaciones/ampliadas/arquitectura/14%20-%2006%20a%2007%20Transicion.png)

![Estado 07](../../docs/presentaciones/ampliadas/arquitectura/15%20-%2007%20Arquitectura%20-%20ECS%20Fargate.png)

## La decisión

**Problema.** La aplicación ya no guarda estado y corre en contenedores, pero seguimos manteniendo dos Linux: parches, Docker, Compose y un arranque que instala y compila en cada instancia nueva.

**Alternativas.** Quedarse en EC2 con Compose, si es suficiente y el equipo lo domina. ECS sobre EC2, si necesitas GPU, controlar el host o aprovechar capacidad ya pagada. Lambda detrás de API Gateway, para peticiones cortas y esporádicas, aunque adaptar una API completa tiene límites. Kubernetes (EKS), solo si de verdad lo necesitas.

**Decisión.** Cuatro piezas, cada una con un papel:

| Pieza | Qué es | Equivale a |
|---|---|---|
| **ECR** | Registro privado de imágenes | Un Docker Hub propio |
| **Task definition** | Qué contenedores, con cuánta CPU, qué variables y qué roles | `compose.yaml` |
| **ECS service** | Mantiene N tareas vivas y las registra en el balanceador | El Auto Scaling group |
| **Fargate** | La máquina donde corren, que no vemos ni parchamos | Las instancias EC2 |

Se retiran **las EC2 que administrábamos y Compose en producción**. Se conservan el Dockerfile, las imágenes, el balanceador y todos los servicios de datos y eventos. Compose sigue siendo la forma de trabajar en tu equipo.

| Ganamos | Asumimos |
|---|---|
| Sin sistema operativo que parchar ni arranque que mantener. | Se paga CPU y memoria por segundo; una EC2 muy aprovechada puede costar menos. |
| Versiones explícitas: una revisión nueva es un despliegue, la anterior es la vuelta atrás. | Sin acceso al host: se diagnostica con logs y eventos. |
| Las tareas arrancan en segundos, con la imagen ya construida. | Un registro, dos roles y una definición que mantener. |

La tarea lleva **dos contenedores**, Nginx y la API, igual que en Compose: es una sola unidad de despliegue. En la etapa 08 quitaremos Nginx.

## Antes de empezar

- [Etapa 06](../06-escalamiento/) funcionando: balanceador con dos instancias sanas.
- Docker encendido en tu equipo y el repositorio actualizado con `git pull`.
- Un documento de texto con los valores del secreto `it-tickets/env`: los vas a copiar a la task definition.

## Consola

### 1. ECR: publicar las imágenes

**ECR → Private repositories → Create repository**, dos veces: `it-tickets-api` e `it-tickets-web`.

En tu equipo, desde la raíz del repositorio:

```bash
REGISTRY=<CUENTA>.dkr.ecr.us-east-1.amazonaws.com
aws ecr get-login-password | docker login --username AWS --password-stdin "$REGISTRY"

for image in api web; do
  docker build --platform linux/amd64 --target "$image" -t "$REGISTRY/it-tickets-$image:v1" .
  docker push "$REGISTRY/it-tickets-$image:v1"
done
```

`--platform` es necesario en equipos ARM, como los Mac con Apple Silicon: la tarea usa x86. El tag `v1` identifica esta versión; no reutilices tags, publica `v2`.

Hasta ahora cada instancia compilaba su propia imagen al arrancar. Desde hoy se construye **una vez** y todas las tareas ejecutan exactamente los mismos bytes.

### 2. Security group y target group

**EC2 → Security Groups → Create**: `it-tickets-task`, VPC del taller, entrada Custom TCP 8080 con origen `it-tickets-alb`.

Agrega reglas para que las tareas lleguen a donde llegaban las instancias:

| Security group | Regla nueva |
|---|---|
| `it-tickets-db` | PostgreSQL (5432), origen `it-tickets-task` |
| `it-tickets-cache` | Custom TCP 6379, origen `it-tickets-task` |
| `it-tickets-alb` (salida) | Custom TCP 8080, destino `it-tickets-task` |

**EC2 → Target groups → Create**: tipo **IP addresses**, nombre `it-tickets-ecs`, HTTP 8080, health check `/api/health`. Cada tarea de Fargate tiene su propia IP; por eso este grupo lista direcciones y no instancias.

### 3. Roles y secreto

**Task role.** IAM → Roles → Create role → AWS service → **Elastic Container Service → Elastic Container Service Task**. Nómbralo `it-tickets-task` y dale las mismas tres políticas en línea que tiene `it-tickets-ec2`: `it-tickets-data`, `it-tickets-events` e `it-tickets-reminders`.

**Clave de sesiones.** Secrets Manager → Store a new secret → Other type → Plaintext: pega solo el valor de `JWT_SECRET`. Nómbralo `it-tickets/jwt`.

**Execution role.** Deja que la consola cree `ecsTaskExecutionRole` en el paso siguiente y después agrégale una política en línea con `secretsmanager:GetSecretValue` sobre `it-tickets/jwt`.

> **Dos roles distintos.** El *execution role* lo usa ECS **antes** de que corra nuestro código: descarga las imágenes, escribe los logs e inyecta el secreto. El *task role* lo usa **nuestro código** para llegar a S3, SQS, Scheduler y Secrets Manager.

### 4. Task definition

**CloudWatch → Log groups → Create**: `/ecs/it-tickets`, retención de 1 semana.

**ECS → Task definitions → Create new task definition**:

| Campo | Valor |
|---|---|
| Family | `it-tickets` |
| Launch type | AWS Fargate, Linux/**X86_64** |
| CPU / Memory | 0.25 vCPU / 0.5 GB |
| Task role | `it-tickets-task` |
| Task execution role | `ecsTaskExecutionRole` |

Contenedor **`app`**: imagen `<REGISTRY>/it-tickets-api:v1`, puerto 8000, log group `/ecs/it-tickets`. Variables de entorno, con los valores de `it-tickets/env`:

| Variable | Valor |
|---|---|
| `AWS_DEFAULT_REGION` | `us-east-1` |
| `DB_HOST`, `DB_SECRET_ARN`, `S3_BUCKET`, `REDIS_URL` | Como en el secreto |
| `DB_NAME` / `PGSSLMODE` | `tickets` / `require` |
| `QUEUE_URL`, `QUEUE_ARN`, `NOTIFY_EMAIL`, `TICKET_DUE_MINUTES` | Como en el secreto |
| `SCHEDULE_GROUP`, `SCHEDULER_ROLE_ARN` | Como en el secreto |
| `JWT_SECRET` | Tipo **ValueFrom**: ARN de `it-tickets/jwt` |

Contenedor **`web`**: imagen `<REGISTRY>/it-tickets-web:v1`, puerto 8080, variable `API_HOST=localhost`, mismo log group y **Startup dependency** sobre `app`.

Los contenedores de una tarea comparten `localhost`, como procesos de una misma máquina. En Compose, Nginx buscaba a la API por el nombre `app`; aquí, en `localhost`.

### 5. Servicio

**ECS → Clusters → Create cluster**: `it-tickets`, con Fargate. Dentro, **Services → Create**:

| Campo | Valor |
|---|---|
| Launch type | Fargate |
| Task definition | `it-tickets`, última revisión |
| Service name / Desired tasks | `it-tickets` / 2 |
| VPC / Subnets | `it-tickets-vpc` / las dos **públicas** |
| Security group | Solo `it-tickets-task` |
| Public IP | **Turned on** |
| Load balancing | ALB existente `it-tickets`, listener 80, contenedor `web:8080`, target group `it-tickets-ecs` |

Si la consola pide una regla del listener, usa prioridad 10 y ruta `/*`.

La IP pública permite a la tarea **salir** hacia ECR, SQS y Secrets Manager. Nadie puede entrar por ella: su security group solo acepta al balanceador. En producción usarías subnets privadas, con NAT gateway o VPC endpoints.

Observa **Events** y luego el target group `it-tickets-ecs`. `RUNNING` significa que el contenedor arrancó; **`healthy`, que la aplicación responde**.

### 6. Corte y prueba

El listener tiene ahora dos destinos. **EC2 → Load balancers → `it-tickets` → Listeners → HTTP:80 → Rules**: la regla `/*` con prioridad 10 envía todo a `it-tickets-ecs`, por delante de la regla por defecto, que sigue apuntando a las instancias.

```bash
export DEMO_USER_PASSWORD=<...> DEMO_IT_PASSWORD=<...>
./labs/00-monolito/probar.sh http://<DNS_DEL_ALB>
for i in 1 2 3 4; do curl -sI http://<DNS_DEL_ALB>/ | grep -i x-served-by; done
```

`X-Served-By` muestra ahora los identificadores de dos tareas. Los tickets de siempre siguen ahí.

**Pierde una tarea.** ECS → Tasks → elige una → **Stop**. El servicio lanza otra en segundos, no en minutos: la imagen ya está construida.

**Apaga las instancias.** Cuando todo pase, pon el Auto Scaling group en 0. No lo elimines todavía: es tu vuelta atrás.

> **ECS Express Mode** crea servicio, balanceador y URL en un paso. Aquí los creamos por separado para entender cada pieza.

## AWS CLI

```bash
aws ecr describe-images --repository-name it-tickets-api \
  --query 'imageDetails[].{Tags:imageTags,Subida:imagePushedAt,Digest:imageDigest}' --output table

aws ecs describe-services --cluster it-tickets --services it-tickets \
  --query 'services[].{Deseadas:desiredCount,Activas:runningCount,Revision:taskDefinition,Evento:events[0].message}'

aws logs tail /ecs/it-tickets --since 10m
```

**Publicar una versión y volver atrás.** Construye y sube `v2`, crea una revisión de la task definition con ese tag y actualiza el servicio:

```bash
aws ecs update-service --cluster it-tickets --service it-tickets --task-definition it-tickets:2
aws ecs wait services-stable --cluster it-tickets --services it-tickets
```

ECS arranca las tareas nuevas, espera a que estén sanas y retira las anteriores. Para volver atrás, el mismo comando con `it-tickets:1`: la base y los archivos no se tocan.

## Terraform

[`terraform/`](terraform/) crea los repositorios, los dos roles, la task definition, el servicio y la regla del listener. Lee de la capa 06 el mapa de variables de la aplicación, el secreto de `JWT_SECRET` y el balanceador.

```bash
cd labs/07-ecs-fargate/terraform
terraform init
terraform apply -target=aws_ecr_repository.image
```

Publica las imágenes con los comandos del paso 1, usando `it-tickets-tf-api` e `it-tickets-tf-web` como nombres, y aplica el resto:

```bash
terraform apply
cd ../../06-escalamiento/terraform && terraform apply -var instances=0
```

## Demo: CI/CD

[`deploy.example.yml`](deploy.example.yml) muestra cómo se publicaría una versión con GitHub Actions: pruebas, imagen en ECR y nueva revisión en ECS. Es un ejemplo y no está activo.

- **OIDC:** GitHub obtiene credenciales temporales. No se guardan claves de AWS en el repositorio.
- La *trust policy* del rol debe limitar el repositorio **y** la rama o el entorno.
- La imagen se etiqueta con el commit, así sabes qué código está desplegado.
- La infraestructura sigue otro ciclo: `terraform plan`, revisión y `apply`.

## Comprobación

- [ ] Las imágenes `v1` están en ECR.
- [ ] Dos tareas `RUNNING` y dos targets `healthy` en `it-tickets-ecs`.
- [ ] `probar.sh` pasa contra el balanceador con el Auto Scaling group en 0.
- [ ] Al detener una tarea, el servicio lanza otra y los datos siguen intactos.
- [ ] Sabes explicar qué hace cada uno de los dos roles.

## Volver atrás

Borra la regla `/*` del listener y sube el Auto Scaling group a 2: el tráfico vuelve a las instancias. Para volver a una versión anterior de la aplicación, actualiza el servicio a la revisión previa.

## Costo y limpieza

Cada tarea cobra CPU y memoria por segundo, más su IP pública. El balanceador sigue cobrando por hora. Consulta la [tabla de costos](../preparacion/README.md#cuánto-cuesta).

Entre prácticas, pon **Desired tasks** en 0. Cuando des por buena la etapa, elimina el Auto Scaling group, la launch template y el target group `it-tickets-ec2`, y termina la instancia original de la etapa 01.

Para eliminar la etapa: servicio y clúster, target group `it-tickets-ecs`, repositorios de ECR, log group, security group `it-tickets-task`, rol `it-tickets-task` y secreto `it-tickets/jwt`.

## Problemas frecuentes

| Síntoma | Causa y solución |
|---|---|
| `CannotPullContainerError` | Revisa el URI y el tag. Si son correctos, falta **Public IP** o la subnet no es pública. |
| `exec format error` | La imagen es ARM. Repite el build con `--platform linux/amd64`. |
| `ResourceInitializationError: unable to pull secrets` | El **execution role** no puede leer `it-tickets/jwt`. |
| La tarea se detiene al arrancar | Lee sus logs. `AccessDenied`: política del **task role**. `timeout` hacia la base: regla 5432 de `it-tickets-db`. |
| `web` se reinicia con `host not found in upstream` | Falta `API_HOST=localhost` en el contenedor `web`. |
| Target `unhealthy` | El servicio debe registrar el contenedor `web` en el puerto 8080, y `it-tickets-task` aceptar ese puerto desde el balanceador. |
| Siguen respondiendo las instancias | Falta la regla `/*` del listener hacia `it-tickets-ecs`. |

**Límites de esta etapa.** Las tareas usan subnets públicas para no enviar su tráfico por el NAT gateway. Dos tareas dan redundancia de cómputo; RDS y la caché siguen en una zona.

**Referencias:** [Fargate](https://docs.aws.amazon.com/AmazonECS/latest/developerguide/getting-started-fargate.html) · [Roles de ECS](https://docs.aws.amazon.com/AmazonECS/latest/developerguide/ecs-iam-role-overview.html) · [Task definitions](https://docs.aws.amazon.com/AmazonECS/latest/developerguide/task_definition_parameters.html) · [OIDC en GitHub Actions](https://docs.github.com/en/actions/security-for-github-actions/security-hardening-your-deployments/configuring-openid-connect-in-amazon-web-services)

**Siguiente:** [08 · Frontend desacoplado](../08-frontend/).
