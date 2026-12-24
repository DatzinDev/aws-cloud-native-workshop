# 10 · Integraciones externas

**Objetivo:** que un sistema de monitoreo abra tickets por su cuenta, con su propia identidad, sin pasar por la interfaz ni poner en riesgo a quienes la usan.

![Transición 09 → 10](../../docs/presentaciones/ampliadas/arquitectura/20%20-%2009%20a%2010%20Transicion.png)

![Estado 10](../../docs/presentaciones/ampliadas/arquitectura/21%20-%2010%20Arquitectura%20-%20Integraciones.png)

## La decisión

**Problema.** Un sistema externo necesita crear tickets. No es una persona: no puede usar la página de Cognito. Puede enviar cien alertas en un minuto o reintentar la misma diez veces. Y si la base de datos está caída en ese momento, la alerta no debería perderse.

**Alternativas, de menos a más piezas:**

| Opción | Cuándo basta |
|---|---|
| Un endpoint más en FastAPI, con su propia autenticación | Pocas alertas y sin picos. **Es la opción más simple y a menudo la correcta.** |
| API Gateway → Lambda que escribe directo en la base | Quieres separar la entrada, y el emisor puede esperar y reintentar. |
| API Gateway → SQS, sin función intermedia | No hay nada que validar antes de encolar. |
| **API Gateway → Lambda → SQS → Lambda** | Hay picos, hay que validar y la alerta no puede perderse si la base falla. |

**Decisión.** La última, porque es la que enseña cuándo estas piezas se justifican. API Gateway **no reemplaza a FastAPI**: la aplicación web sigue igual. Se agrega una entrada independiente.

| Ganamos | Asumimos |
|---|---|
| Una avalancha de alertas no afecta a la interfaz. | Cuatro piezas más, con sus permisos y sus logs. |
| Identidad propia, con permiso para una sola cosa. | **202 significa "recibido", no "ticket creado".** |
| La cola absorbe picos y caídas de la base. | Duplicados: hay que reconocerlos. |
| Se reutilizan las reglas de negocio, el correo y el recordatorio. | Más conexiones a RDS que limitar. |

**Identidad técnica.** El sistema externo asume un rol de IAM cuyo único permiso es invocar esta ruta, y firma cada petición con credenciales temporales (SigV4). API Gateway comprueba la firma **antes** de ejecutar nuestro código. Una *API key* no sirve para esto: identifica a un cliente para medir su uso, no lo autentica.

**No hay un tercer rol humano.** Los tickets de alertas pertenecen a una cuenta explícita, `monitoreo@example.com`, con rol User y sin contraseña: nadie inicia sesión como ella. IT los ve como cualquier otro.

**Idempotencia.** Cada alerta trae `source` y `external_id`. La base tiene una restricción única sobre ese par: si la misma alerta llega dos veces, por un reintento del emisor o porque SQS la entregó dos veces, el resultado es **un** ticket.

## Antes de empezar

- [Etapa 09](../09-cognito/) funcionando.
- El NAT gateway de la etapa 05 existe: la función que crea tickets vive en la VPC y lo necesita.
- curl 7.75 o posterior (`curl --version`), que sabe firmar peticiones.

## Consola

### 1. Cola de ingesta

**SQS → Create queue**, dos veces, como en la etapa 04:

| Campo | Primero | Después |
|---|---|---|
| Name | `it-tickets-ingest-dlq` | `it-tickets-ingest` |
| Visibility timeout | Predeterminado | **90 segundos** |
| Dead-letter queue | — | `it-tickets-ingest-dlq`, Maximum receives 3 |

Una cola aparte de la de correos: un pico de alertas no debe retrasar los avisos de los tickets que crean las personas.

### 2. Función de entrada

**Lambda → Create function**: `it-tickets-ingest-entry`, Python 3.13. Pega [`lambda/entry.py`](lambda/entry.py), handler `lambda_function.handler`, variable `INGEST_QUEUE_URL` con la URL de la cola. En su rol, una política en línea con `sqs:SendMessage` sobre `it-tickets-ingest`.

Esta función valida el formato y encola. **No toca la base de datos ni está en la VPC**: arranca rápido y no puede agotar conexiones. Responde 202 solo después de que SQS acepta el mensaje.

### 3. Función que crea el ticket

Empaqueta en tu equipo. Es el mismo paquete de la etapa 04, con otro punto de entrada:

```bash
./labs/04-notificaciones/lambda/build.sh labs/10-integracion/lambda/build labs/10-integracion/lambda/ingest.py
(cd labs/10-integracion/lambda/build && zip -qr ../worker.zip .)
```

**Lambda → Create function**: `it-tickets-ingest-worker`, Python 3.13. Sube el zip.

| Configuración | Valor |
|---|---|
| Handler | `ingest.handler` |
| Timeout / Memoria | 15 segundos / 256 MB |
| VPC | La del taller, subnets **privadas**, security group `it-tickets-worker` |
| Variables | Las mismas del contenedor `app`, salvo las `COGNITO_*` y `JWT_SECRET` |
| Trigger | SQS `it-tickets-ingest`, Batch size 1, **Maximum concurrency 2** |

Permisos de su rol: `AWSLambdaVPCAccessExecutionRole`, `AWSLambdaSQSQueueExecutionRole`, lectura del secreto de la base, y las políticas `it-tickets-events` e `it-tickets-reminders`.

En `it-tickets-cache`, agrega una regla 6379 con origen `it-tickets-worker`: un ticket nuevo invalida las listas en caché.

[`lambda/ingest.py`](lambda/ingest.py) tiene diez líneas. Llama a `create_from_alert()` de [`app/tickets.py`](../../backend/app/tickets.py), que usa la misma `create_ticket()` que el botón de la interfaz: mismo vencimiento, mismo correo, mismo recordatorio.

**Maximum concurrency 2** es el límite que protege a RDS: lleguen las alertas que lleguen, hay como mucho dos conexiones nuevas. El resto espera en la cola.

### 4. API Gateway

**API Gateway → Create API → HTTP API**:

| Campo | Valor |
|---|---|
| Integration | Lambda `it-tickets-ingest-entry` |
| Name | `it-tickets-ingest` |
| Route | `POST /integrations/alerts` |
| Stage | `$default`, auto-deploy |

Después, **Routes → POST /integrations/alerts → Attach authorization → IAM**. Y en **Throttling**, limita el stage a 5 peticiones por segundo con ráfaga de 10.

Copia la **Invoke URL**.

### 5. Identidad del sistema externo

**IAM → Roles → Create role → AWS account → This account**. Nómbralo `it-tickets-ingest-client`, con esta política en línea:

```json
{
  "Version": "2012-10-17",
  "Statement": [{
    "Effect": "Allow",
    "Action": "execute-api:Invoke",
    "Resource": "arn:aws:execute-api:us-east-1:<CUENTA>:<API_ID>/*/POST/integrations/alerts"
  }]
}
```

### 6. Prueba

Hazte pasar por el sistema de monitoreo. En una terminal nueva:

```bash
API=<INVOKE_URL>/integrations/alerts
eval "$(aws sts assume-role --role-arn <ARN_DEL_ROL_CLIENTE> --role-session-name monitoreo \
  --query 'Credentials.[AccessKeyId,SecretAccessKey,SessionToken]' --output text |
  awk '{print "export AWS_ACCESS_KEY_ID="$1" AWS_SECRET_ACCESS_KEY="$2" AWS_SESSION_TOKEN="$3}')"

alerta() {
  curl -s -w '\n%{http_code}\n' "$API" --aws-sigv4 "aws:amz:us-east-1:execute-api" \
    --user "$AWS_ACCESS_KEY_ID:$AWS_SECRET_ACCESS_KEY" -H "x-amz-security-token: $AWS_SESSION_TOKEN" \
    -H 'Content-Type: application/json' -d "$1"
}

alerta '{"source":"monitoreo","external_id":"disco-42","subject":"Disco lleno en srv-01","description":"Uso al 95 %"}'
```

Responde **202** con un `correlation_id`. Segundos después:

1. Entra como IT: el ticket aparece, a nombre de `monitoreo@example.com`.
2. Llega el correo, y en Scheduler hay un horario para ese ticket.

Ahora los casos que justifican el diseño:

```bash
# La misma alerta otra vez: 202, y sigue habiendo UN ticket.
alerta '{"source":"monitoreo","external_id":"disco-42","subject":"Disco lleno en srv-01","description":"Uso al 95 %"}'

# Inválida: 400, y no llega a la cola.
alerta '{"source":"monitoreo","subject":"Sin identificador"}'

# Sin firma: 403. Nuestro código ni se ejecuta.
curl -s -o /dev/null -w '%{http_code}\n' "$API" -H 'Content-Type: application/json' -d '{}'
```

**Simula la base caída.** En `it-tickets-db`, borra la regla 5432 de `it-tickets-worker` y envía otra alerta con otro `external_id`. Sigue respondiendo **202** y la interfaz web funciona con normalidad. El mensaje se reintenta tres veces y acaba en la DLQ. Restaura la regla y reenvía desde la DLQ con **Start DLQ redrive**: el ticket aparece.

Eso es lo que compra la cola: la alerta se aceptó cuando el sistema no podía procesarla.

## AWS CLI

Sigue una alerta por las dos funciones con su `correlation_id`:

```bash
aws logs tail /aws/lambda/it-tickets-ingest-entry --since 10m
aws logs tail /aws/lambda/it-tickets-ingest-worker --since 10m --filter-pattern '"<CORRELATION_ID>"'

QUEUE_URL=$(aws sqs get-queue-url --queue-name it-tickets-ingest --query QueueUrl --output text)
aws sqs get-queue-attributes --queue-url "$QUEUE_URL" \
  --attribute-names ApproximateNumberOfMessages ApproximateNumberOfMessagesNotVisible

aws apigatewayv2 get-routes --api-id <API_ID> \
  --query 'Items[].{Ruta:RouteKey,Autorizacion:AuthorizationType}' --output table
```

Los logs llevan identificadores, no el contenido de la alerta.

## Terraform

[`terraform/`](terraform/) crea la cola, las dos funciones, la API con autorización IAM y el rol del cliente. Reutiliza de las capas anteriores la red, el security group de las funciones, las políticas de eventos y recordatorios, y el mapa de variables de la aplicación.

```bash
./labs/04-notificaciones/lambda/build.sh labs/10-integracion/lambda/build labs/10-integracion/lambda/ingest.py

cd labs/10-integracion/terraform
terraform init
terraform apply
terraform output
```

| Archivo | Contenido |
|---|---|
| `main.tf` | Colas, las dos funciones y sus permisos |
| `api.tf` | HTTP API, ruta con IAM, límites y rol del cliente |

## Comprobación

- [ ] Una alerta válida y firmada recibe 202 y el ticket aparece en la interfaz, con correo y horario.
- [ ] Repetir el `external_id` no crea otro ticket.
- [ ] Una alerta inválida recibe 400 y una sin firma, 403; ninguna llega a la cola.
- [ ] Con la base inaccesible, la alerta se acepta, acaba en la DLQ y se recupera con *redrive*.
- [ ] La interfaz web siguió funcionando durante todo el ejercicio.

## Volver atrás

Esta etapa no reemplaza nada: se quita sin afectar a la aplicación. Para detener la entrada, desactiva la ruta o el trigger de la función; los mensajes en cola esperan hasta 4 días. No borres la DLQ para "limpiar": investígala. Los tickets ya creados son tickets normales y se quedan.

## Costo y limpieza

API Gateway, Lambda y SQS cobran por uso: aquí, centavos o nada. La función en la VPC depende del NAT gateway de la etapa 05, que sí cobra por hora.

Para eliminar la etapa: API, las dos funciones y sus roles, ambas colas, el rol del cliente y los dos log groups. Con Terraform, `terraform destroy` en esta carpeta.

### Limpieza completa del curso

Guarda tu evidencia **antes** de eliminar recursos. Con Terraform, ejecuta `terraform destroy` en cada capa, **de la 10 a la 01**; cada una depende de las anteriores. Terraform **no** elimina lo que creaste en la consola: ahí, sigue la sección de limpieza de cada etapa en el mismo orden inverso.

Al día siguiente, revisa **Billing → Bills** y comprueba que no queden: NAT gateway ni Elastic IP, balanceador, RDS ni snapshots, nodo de ElastiCache, tareas de ECS, instancias ni discos. La alerta de presupuesto avisa, pero no detiene el gasto.

## Problemas frecuentes

| Síntoma | Causa y solución |
|---|---|
| 403 `Forbidden` con la petición firmada | El rol no permite esa ruta, las credenciales caducaron (duran una hora) o la región de la firma no es la de la API. |
| 403 `Missing Authentication Token` | La ruta o el método no coinciden: debe ser `POST /integrations/alerts`. |
| 500 al enviar una alerta válida | La función de entrada no puede escribir en la cola: revisa su rol y `INGEST_QUEUE_URL`. |
| 202, pero el ticket no aparece | Mira la cola y la DLQ. `Task timed out`: la función no tiene salida (NAT) o no llega a RDS. |
| El ticket aparece, pero la lista de IT no cambia | La función no pudo invalidar la caché: falta la regla 6379 desde `it-tickets-worker`. Se corrige sola al vencer el TTL. |
| `curl: option --aws-sigv4: is unknown` | curl es anterior a 7.75. Actualízalo o usa `awscurl`. |

**Límites de esta etapa**

- Entre guardar el ticket y encolar su correo hay la misma ventana que en la aplicación web.
- Cada ejecución abre su propia conexión a RDS. Con mucho volumen habría que subir la concurrencia y, si las conexiones se vuelven el cuello de botella, considerar RDS Proxy. No antes de medirlo.

## Cierre: ¿hasta qué etapa conviene llegar?

El estado 10 no es "mejor" que el 00. Cada etapa quitó una responsabilidad y añadió un costo, una dependencia y algo nuevo que entender. Para una aplicación interna pequeña, la etapa 01 o la 02 pueden ser la respuesta correcta.

Elige una etapa que **no** aplicarías a un proyecto tuyo y explica por qué. Saber cuándo no usar un servicio es el objetivo del curso. La [matriz de decisiones](../../docs/arquitectura/MATRIZ-DE-DECISIONES.md) resume cada intercambio.

**Referencias:** [HTTP API](https://docs.aws.amazon.com/apigateway/latest/developerguide/http-api.html) · [Autorización IAM en HTTP API](https://docs.aws.amazon.com/apigateway/latest/developerguide/http-api-access-control-iam.html) · [Lambda con SQS](https://docs.aws.amazon.com/lambda/latest/dg/with-sqs.html) · [Lambda en una VPC](https://docs.aws.amazon.com/lambda/latest/dg/configuration-vpc.html)
