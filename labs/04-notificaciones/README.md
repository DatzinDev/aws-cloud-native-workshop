# 04 · Notificaciones administradas

**Objetivo:** reemplazar RabbitMQ, el worker permanente y el servidor SMTP por SQS, Lambda y SES, y ver qué pasa cuando un envío falla.

![Transición 03 → 04](../../docs/presentaciones/ampliadas/arquitectura/08%20-%2003%20a%2004%20Transicion.png)

![Estado 04](../../docs/presentaciones/ampliadas/arquitectura/09%20-%2004%20Arquitectura%20-%20Notificaciones.png)

## La decisión

**Problema.** El broker, el worker y el correo siguen dependiendo de la instancia: tres procesos encendidos todo el día para un trabajo ocasional, sin reintentos visibles ni un lugar donde queden los mensajes que fallan.

**Alternativas.** Mantener RabbitMQ, o usar Amazon MQ, si necesitas AMQP o enrutamiento por exchanges. Un worker en contenedor, si el trabajo es largo o mantiene conexiones abiertas. SNS o un bus de EventBridge, solo si varios consumidores distintos necesitan el mismo evento; aquí hay uno.

**Decisión.** Una cola SQS Standard con su DLQ, una función Lambda que la consume y SES para enviar. **Cron sigue en EC2** y ahora publica en SQS; lo retiramos en la etapa 05.

| Ganamos | Asumimos |
|---|---|
| Sin broker ni worker que operar. | SQS no es AMQP: una cola simple, sin orden garantizado. |
| Reintentos, DLQ y métricas incluidos. | Entrega *al menos una vez*: puede haber duplicados. |
| Se paga por mensaje y por ejecución, no por hora. | Límites de Lambda (tiempo, tamaño) y arranque en frío. |
| Un fallo de correo no toca la aplicación. | SES en *sandbox*: solo direcciones verificadas, con cuotas. |

SQS, Lambda y SES están **fuera de nuestra VPC**. La aplicación los usa con su rol de IAM.

## Antes de empezar

- [Etapa 03](../03-cache/) completa.
- Un correo al que tengas acceso. Será remitente y destinatario.
- `git pull` en la instancia y en tu equipo.

## Consola

### 1. SES: verificar tu correo

**Amazon SES → Identities → Create identity → Email address**. Escribe tu correo y abre el enlace que te envía AWS. Revisa también la carpeta de spam.

Las cuentas nuevas están en el *sandbox*: solo pueden enviar a direcciones verificadas. Para el laboratorio es suficiente.

### 2. SQS: cola y DLQ

**SQS → Create queue**, dos veces y en este orden:

| Campo | Primero | Después |
|---|---|---|
| Type | Standard | Standard |
| Name | `it-tickets-dlq` | `it-tickets-notifications` |
| Visibility timeout | Predeterminado | **60 segundos** |
| Dead-letter queue | — | Enabled: `it-tickets-dlq`, **Maximum receives 3** |

Mientras un consumidor procesa un mensaje, este queda oculto durante el *visibility timeout*. Si falla, reaparece. Al tercer fallo pasa a la DLQ, donde puedes investigarlo sin bloquear a los demás.

El *visibility timeout* debe ser varias veces el tiempo máximo de la función (AWS recomienda seis): si fuera menor, el mensaje reaparecería mientras todavía se procesa.

SQS **no es RabbitMQ con otro nombre**: no hay exchanges ni enrutamiento, el orden no está garantizado y cada mensaje se entrega *al menos* una vez. Para nuestra única cola de avisos, basta.

Anota la **URL** y el **ARN** de `it-tickets-notifications`.

### 3. Lambda: el worker

**Lambda → Create function → Author from scratch**: `it-tickets-worker`, Python 3.13, x86_64.

La función ejecuta **el mismo código** que el worker de Compose ([`app/worker.py`](../../backend/app/worker.py)). [`lambda/handler.py`](lambda/handler.py) solo cambia los extremos: lee de SQS en lugar de RabbitMQ y envía con SES en lugar de SMTP. Empaquétalo en tu equipo:

```bash
./labs/04-notificaciones/lambda/build.sh labs/04-notificaciones/lambda/build labs/04-notificaciones/lambda/handler.py
(cd labs/04-notificaciones/lambda/build && zip -qr ../worker.zip .)
```

1. **Code → Upload from → .zip file**: sube `labs/04-notificaciones/lambda/worker.zip`.
2. **Runtime settings → Edit → Handler**: `handler.handler`.
3. **Configuration → General configuration**: Timeout 10 segundos, memoria 256 MB.
4. **Configuration → Environment variables**: `SENDER_EMAIL` con tu correo.
5. **Configuration → Permissions**: abre el rol. Agrega la política administrada `AWSLambdaSQSQueueExecutionRole` y esta política en línea:

```json
{
  "Version": "2012-10-17",
  "Statement": [{
    "Effect": "Allow",
    "Action": "ses:SendEmail",
    "Resource": "*",
    "Condition": { "StringEquals": { "ses:FromAddress": "<TU_CORREO>" } }
  }]
}
```

6. **Add trigger → SQS → `it-tickets-notifications`**, con **Batch size 1** y **Maximum concurrency 2**.

Nadie "arranca" esta función: Lambda consulta la cola por nosotros y la invoca cuando hay mensajes. Sin mensajes no se ejecuta ni cobra.

Prueba el recorrido completo: en la cola, **Send and receive messages → Send message**:

```json
{"type": "ticket_created", "event_id": "prueba-1", "ticket_id": 1, "recipient": "<TU_CORREO>"}
```

Debe llegar un correo en unos segundos.

### 4. CloudWatch

1. **Log groups → `/aws/lambda/it-tickets-worker`**: cada envío deja una línea con el `event_id` y el ticket.
2. **Provoca un fallo**: envía a la cola `{"type": "desconocido", "event_id": "prueba-2", "ticket_id": 1, "recipient": "x"}`. Verás tres errores, separados por un minuto, y el mensaje acabará en `it-tickets-dlq`.
3. **Alarms → Create alarm**: métrica SQS → `it-tickets-dlq` → `ApproximateNumberOfMessagesVisible`, estadística Maximum, periodo 1 minuto, mayor que 0. Quita la notificación y nómbrala `it-tickets-dlq`.

La alarma avisa de que hay trabajo fallido, aunque ningún usuario haya visto un error.

### 5. Conectar la aplicación

**Permisos.** Agrega esta política en línea al rol `it-tickets-ec2` y nómbrala `it-tickets-events`:

```json
{
  "Version": "2012-10-17",
  "Statement": [{
    "Effect": "Allow",
    "Action": "sqs:SendMessage",
    "Resource": "<ARN_DE_LA_COLA>"
  }]
}
```

La aplicación solo puede **enviar** a esta cola. No puede leerla, vaciarla ni tocar otras.

**Vaciar la cola anterior.** En la instancia, comprueba que RabbitMQ no tiene mensajes pendientes. Si los hay, espera a que el worker termine:

```bash
cd app
docker compose exec queue rabbitmqctl list_queues name messages
```

**Corte.** Detén los tres servicios, quita `queue` de `COMPOSE_PROFILES` y agrega la cola nueva en `.env`:

```bash
docker compose stop queue worker mail
nano .env
```

```bash
COMPOSE_PROFILES=cron
QUEUE_URL=<URL_DE_LA_COLA>
QUEUE_ARN=<ARN_DE_LA_COLA>
NOTIFY_EMAIL=<TU_CORREO>
TICKET_DUE_MINUTES=5
```

```bash
docker compose up -d
docker compose ps
```

Quedan tres contenedores: `web`, `app` y `cron`. Con `QUEUE_URL` definido, la aplicación y cron publican en SQS; nunca en los dos sitios a la vez.

**Prueba final:**

1. `./labs/00-monolito/probar.sh` sigue pasando.
2. Como User, crea **dos** tickets. La respuesta es inmediata y llegan dos correos reales.
3. Como IT, resuelve uno.
4. A los 5 o 6 minutos llega el recordatorio **solo del otro**: cron lo encontró vencido y lo publicó en SQS.
5. Pausa el consumidor: **Lambda → Configuration → Triggers → Disable**. Crea un ticket: se guarda, y el mensaje espera en la cola. Reactívalo y el correo llega.

## AWS CLI

Un mensaje puede entrar a la cola sin pasar por la API, algo útil para diagnosticar:

```bash
cat > mensaje.json <<'JSON'
{"type": "ticket_created", "event_id": "prueba-99", "ticket_id": 99, "recipient": "<TU_CORREO>"}
JSON

QUEUE_URL=$(aws sqs get-queue-url --queue-name it-tickets-notifications --query QueueUrl --output text)
aws sqs send-message --queue-url "$QUEUE_URL" --message-body file://mensaje.json

aws logs tail /aws/lambda/it-tickets-worker --since 10m
aws sqs get-queue-attributes --queue-url "$QUEUE_URL" \
  --attribute-names ApproximateNumberOfMessages ApproximateNumberOfMessagesNotVisible
```

Revisa qué hay en la DLQ:

```bash
DLQ_URL=$(aws sqs get-queue-url --queue-name it-tickets-dlq --query QueueUrl --output text)
aws sqs receive-message --queue-url "$DLQ_URL" --visibility-timeout 0
```

No vacíes la DLQ para "limpiar": es la evidencia de lo que falló. Tras corregir la causa, **SQS → `it-tickets-dlq` → Start DLQ redrive** devuelve los mensajes a la cola original.

## Terraform

[`terraform/`](terraform/) crea la identidad de SES, las colas, la función, sus permisos, la política de la aplicación y la alarma. Empaqueta antes la función:

```bash
./labs/04-notificaciones/lambda/build.sh labs/04-notificaciones/lambda/build labs/04-notificaciones/lambda/handler.py

cd labs/04-notificaciones/terraform
export TF_VAR_notify_email=<TU_CORREO>
terraform init
terraform apply
terraform output -raw env
```

Abre el enlace de verificación que envía SES, agrega esas líneas al `.env` de la instancia y sigue el **corte** del paso 5.

## Comprobación

- [ ] `probar.sh` pasa sin RabbitMQ, worker ni Mailpit en la instancia.
- [ ] Crear un ticket envía un correo real sin demorar la respuesta.
- [ ] Con el trigger desactivado, el ticket se guarda y el correo llega al reactivarlo.
- [ ] El mensaje erróneo está en la DLQ y la alarma se activó.
- [ ] El recordatorio de cron llega por SQS.

## Volver atrás

Agrega `queue` a `COMPOSE_PROFILES`, borra `QUEUE_URL` y `QUEUE_ARN` del `.env` y ejecuta `docker compose up -d`. Antes, deja que Lambda vacíe la cola de SQS: un mensaje que quede ahí no lo leerá el worker local. Nunca publiques en las dos colas a la vez, o cada aviso saldrá dos veces.

## Costo y limpieza

SQS, Lambda y SES cobran por uso: en esta práctica, centavos o nada. La alarma de CloudWatch tiene un costo mensual pequeño. Nada de esta etapa cobra por hora.

Para eliminarla: función Lambda y su rol, ambas colas, alarma, identidad de SES y el log group `/aws/lambda/it-tickets-worker`. Con Terraform, `terraform destroy` en esta carpeta.

## Problemas frecuentes

| Síntoma | Causa y solución |
|---|---|
| `Email address is not verified` | Abre el enlace de SES. En el sandbox, el destinatario también debe estar verificado. |
| `AccessDenied` en `ses:SendEmail` | El correo de la política debe coincidir con `SENDER_EMAIL`. |
| Lambda: `Unable to import module` o `Handler not found` | El handler debe ser `handler.handler`, y el zip debe tener `handler.py` y la carpeta `app/` en la raíz, no dentro de `build/`. |
| La cola se llena y Lambda no se ejecuta | Falta el trigger, o `AWSLambdaSQSQueueExecutionRole` en su rol. |
| No llega el correo de un ticket nuevo | Busca `Could not queue the email` con `docker compose logs app`. El ticket se guarda aunque falle el aviso. |
| `build.sh`: no encuentra Docker | El empaquetado instala las librerías dentro de un contenedor de Python 3.13, igual al de Lambda. Arranca Docker. |
| No hay logs de la función | Revisa los permisos de CloudWatch Logs en el rol de Lambda. |

**Límites de esta etapa**

- Guardar el ticket y enviar el mensaje no es una operación atómica: si la aplicación cae entre ambos pasos, se pierde el aviso. Cuando eso no es aceptable, se usa un *transactional outbox*.
- SQS puede entregar un mensaje dos veces, y entonces llegan dos correos. El worker local lo evitaba anotando cada `event_id` en la base; esta función todavía no tiene acceso a ella. Lo resolvemos en la etapa 05.
- Por el mismo motivo, la función aún no comprueba si el ticket sigue abierto antes de recordar. Hoy lo comprueba cron al publicar.

**Referencias:** [Lambda con SQS](https://docs.aws.amazon.com/lambda/latest/dg/with-sqs.html) · [Configurar SQS con Lambda](https://docs.aws.amazon.com/lambda/latest/dg/services-sqs-configure.html) · [Políticas de SES](https://docs.aws.amazon.com/ses/latest/dg/control-user-access.html) · [Sandbox de SES](https://docs.aws.amazon.com/ses/latest/dg/request-production-access.html)

**Siguiente:** [05 · Recordatorios programados](../05-recordatorios/).
