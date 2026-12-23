# 04 · Eventos y operación

**Objetivo:** enviar correos y recordatorios sin que el usuario espere, y saber qué ocurre cuando algo falla.

```text
ECS / API ──────────────► SQS ──► Lambda ──► SES ──► tu correo
    │                      ▲  │
    └► EventBridge         │  └─ tras 3 fallos ──► DLQ ──► alarma de CloudWatch
       Scheduler ──────────┘
       (al vencer el ticket)
```

| Bloque | Tiempo |
|---|---|
| Conceptos | 15 min |
| [Consola](#consola) | 65 min |
| [AWS CLI](#aws-cli) | 15 min |
| [Terraform](#terraform) y [CI/CD](#demo-cicd) | 20 min |
| [Comprobación](#comprobación) y cierre | 5 min |

## Antes de empezar

- [Sesión 3](../03-cloud-native/) funcionando, con el servicio de ECS en 1 tarea.
- La imagen en ECR construida con el código actual del repositorio.
- Un correo al que tengas acceso. Será remitente y destinatario.

## Consola

### 1. SES: verificar tu correo (5 min)

**Amazon SES → Identities → Create identity → Email address**. Escribe tu correo y abre el enlace que te envía AWS. Revisa también la carpeta de spam.

Las cuentas nuevas están en el *sandbox*: solo pueden enviar a direcciones verificadas. Para el laboratorio es suficiente.

### 2. SQS: cola y DLQ (10 min)

**SQS → Create queue**, dos veces y en este orden:

| Campo | Primero | Después |
|---|---|---|
| Type | Standard | Standard |
| Name | `it-tickets-dlq` | `it-tickets-notifications` |
| Visibility timeout | Predeterminado | **30 segundos** |
| Dead-letter queue | — | Enabled: `it-tickets-dlq`, **Maximum receives 3** |

Mientras un consumidor procesa un mensaje, este queda oculto durante el *visibility timeout*. Si falla, reaparece. Al tercer fallo pasa a la DLQ, donde puedes investigarlo sin bloquear a los demás.

Anota la **URL** y el **ARN** de `it-tickets-notifications`.

### 3. Lambda: el worker (15 min)

**Lambda → Create function → Author from scratch**: `it-tickets-worker`, Python 3.13, x86_64.

1. Pega el contenido de [`lambda/worker.py`](lambda/worker.py) en `lambda_function.py` y pulsa **Deploy**.
2. **Runtime settings → Edit → Handler**: `lambda_function.handler`.
3. **Configuration → General configuration → Timeout**: 5 segundos.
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

6. **Add trigger → SQS → `it-tickets-notifications`**, con **Batch size 1**.

Prueba el recorrido completo: en la cola, **Send and receive messages → Send message**:

```json
{"type": "ticket_created", "ticket_id": 1, "recipient": "<TU_CORREO>"}
```

Debe llegar un correo en unos segundos.

### 4. EventBridge Scheduler (10 min)

**EventBridge → Scheduler → Schedule groups → Create**: `it-tickets`.

Después, **Schedules → Create schedule**:

| Campo | Valor |
|---|---|
| Name / Group | `prueba` / `it-tickets` |
| Occurrence | One-time, dentro de 3 minutos; revisa la zona horaria |
| Flexible time window | Off |
| Target | Amazon SQS → SendMessage → `it-tickets-notifications` |
| Message | El mismo JSON, con `"type": "ticket_due"` |
| Action after completion | DELETE |
| Execution role | **Create new role** |

Anota el ARN del rol creado: la aplicación lo reutilizará. Continúa mientras llega el recordatorio.

### 5. CloudWatch (8 min)

1. **Log groups → `/aws/lambda/it-tickets-worker`**: cada envío deja una línea con el ticket y el identificador de SES.
2. **Provoca un fallo**: envía a la cola `{"type": "desconocido", "ticket_id": 1, "recipient": "x"}`. Verás tres errores, separados por unos 30 segundos, y el mensaje acabará en `it-tickets-dlq`.
3. **Alarms → Create alarm**: métrica SQS → `it-tickets-dlq` → `ApproximateNumberOfMessagesVisible`, estadística Maximum, periodo 1 minuto, mayor que 0. Quita la notificación y nómbrala `it-tickets-dlq`.

La alarma avisa de que hay trabajo fallido, aunque ningún usuario haya visto un error.

### 6. Conectar la aplicación (17 min)

**Permisos.** Agrega esta política en línea al rol `it-tickets-task` y nómbrala `notifications`:

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Effect": "Allow",
      "Action": "sqs:SendMessage",
      "Resource": "<ARN_DE_LA_COLA>"
    },
    {
      "Effect": "Allow",
      "Action": ["scheduler:CreateSchedule", "scheduler:DeleteSchedule"],
      "Resource": "arn:aws:scheduler:us-east-1:<CUENTA>:schedule/it-tickets/ticket-*"
    },
    {
      "Effect": "Allow",
      "Action": "iam:PassRole",
      "Resource": "<ARN_DEL_ROL_DE_SCHEDULER>",
      "Condition": { "StringEquals": { "iam:PassedToService": "scheduler.amazonaws.com" } }
    }
  ]
}
```

`iam:PassRole` permite entregar un rol a un servicio. Sin esa restricción, la aplicación podría pasarle a Scheduler un rol con más permisos que ella.

**Configuración.** ECS → Task definitions → `it-tickets` → **Create new revision**. Agrega:

| Variable | Valor |
|---|---|
| `QUEUE_URL` / `QUEUE_ARN` | URL y ARN de `it-tickets-notifications` |
| `SCHEDULE_GROUP` | `it-tickets` |
| `SCHEDULER_ROLE_ARN` | ARN del rol del paso 4 |
| `NOTIFY_EMAIL` | Tu correo |
| `TICKET_DUE_MINUTES` | `5` |

Actualiza el servicio a la nueva revisión y espera a que el target esté `Healthy`.

**Prueba final:**

1. Como User, crea **dos** tickets. La respuesta es inmediata y llegan dos correos.
2. En **Scheduler → Schedules** aparecen `ticket-<ID>` para ambos.
3. Como IT, resuelve uno: su schedule desaparece.
4. A los 5 minutos llega el recordatorio **solo del otro**.

## AWS CLI

Un mensaje puede entrar a la cola sin pasar por la API, algo útil para diagnosticar:

```bash
cat > mensaje.json <<'JSON'
{"type": "ticket_created", "ticket_id": 99, "recipient": "<TU_CORREO>"}
JSON

QUEUE_URL=$(aws sqs get-queue-url --queue-name it-tickets-notifications --query QueueUrl --output text)
aws sqs send-message --queue-url "$QUEUE_URL" --message-body file://mensaje.json

aws logs tail /aws/lambda/it-tickets-worker --since 10m
aws scheduler list-schedules --group-name it-tickets --query 'Schedules[].Name'
```

Revisa qué hay en la DLQ:

```bash
DLQ_URL=$(aws sqs get-queue-url --queue-name it-tickets-dlq --query QueueUrl --output text)
aws sqs receive-message --queue-url "$DLQ_URL" --visibility-timeout 0
```

Tras corregir un fallo, **SQS → `it-tickets-dlq` → Start DLQ redrive** devuelve los mensajes a la cola original.

## Terraform

[`terraform/`](terraform/) crea las colas, la función, los roles, el grupo de schedules y la alarma. En clase la muestra el instructor ya aplicada.

Observa el reparto de responsabilidades: **Terraform administra lo estable** y **la aplicación crea un schedule por ticket**. Si los schedules estuvieran en Terraform, habría que aplicar cambios con cada solicitud.

## Demo: CI/CD

[`deploy.example.yml`](deploy.example.yml) muestra cómo se publicaría una versión con GitHub Actions: pruebas, imagen en ECR y nueva revisión en ECS. Es solo un ejemplo y no está activo.

- **OIDC:** GitHub obtiene credenciales temporales. No se guardan claves de AWS en el repositorio.
- La *trust policy* del rol debe limitar el repositorio **y** la rama o el entorno.
- La imagen se etiqueta con el commit, así sabes qué código está desplegado.
- La infraestructura sigue otro ciclo: `terraform plan`, revisión y `apply`.

## Comprobación

- [ ] Crear un ticket envía un correo sin demorar la respuesta.
- [ ] Resolver un ticket elimina su recordatorio.
- [ ] El recordatorio del ticket pendiente llega al vencer.
- [ ] El mensaje erróneo está en la DLQ y la alarma se activó.
- [ ] Sabes encontrar los logs de ECS y de Lambda.

## Cierre del curso

Completa el examen y guarda tu evidencia **antes** de eliminar recursos.

### Limpieza completa

Sigue este orden; cada paso elimina algo de lo que depende el siguiente:

1. **Sesión 4:** schedule group `it-tickets` (borra sus schedules), función Lambda, ambas colas, alarma, identidad de SES y los roles de Lambda y Scheduler.
2. **Sesión 3:** su [lista de limpieza](../03-cloud-native/#si-no-vas-a-continuar-el-taller), que continúa con las sesiones 2 y 1.
3. **Log groups** `/ecs/it-tickets` y `/aws/lambda/it-tickets-worker`.

Si aplicaste Terraform, ejecuta `terraform destroy` en cada capa, de la 4 a la 1. Terraform **no** elimina lo que creaste en la consola.

Al día siguiente, revisa **Billing → Bills**. Comprueba que no queden RDS, snapshots, load balancers, discos ni Elastic IP. La alerta de presupuesto avisa, pero no detiene el gasto.

### Si perdiste esta sesión

Con las capas 1 a 3 aplicadas con Terraform:

```bash
cd labs/04-event-driven/terraform
export TF_VAR_notify_email=<TU_CORREO>
terraform init
terraform apply
terraform output -json session3_tfvars > ../../03-cloud-native/terraform/sesion4.auto.tfvars.json

cd ../../03-cloud-native/terraform
terraform apply
```

El segundo `apply` publica una nueva revisión con la configuración de la cola. Abre el enlace de verificación de SES antes de probar.

## Problemas frecuentes

| Síntoma | Causa y solución |
|---|---|
| `Email address is not verified` | Abre el enlace de SES. En el sandbox, el destinatario también debe estar verificado. |
| `AccessDenied` en `ses:SendEmail` | El correo de la política debe coincidir con `SENDER_EMAIL`. |
| Lambda: `Unable to import module` o `Handler not found` | El handler debe ser `lambda_function.handler`. |
| La cola se llena y Lambda no se ejecuta | Falta el trigger, o `AWSLambdaSQSQueueExecutionRole` en su rol. |
| No llega el correo de un ticket nuevo | Busca `Could not queue the email` en `/ecs/it-tickets`. El ticket se guarda aunque falle el aviso. |
| No aparece el schedule | Busca `Could not schedule the reminder`. Suele ser `iam:PassRole` o el nombre del grupo. |
| El schedule se ejecuta y no llega nada | El rol de Scheduler no puede escribir en la cola, o su *trust policy* apunta a otro grupo. |
| No hay logs de la función | Revisa los permisos de CloudWatch Logs en el rol de Lambda. |

**Límites del laboratorio**

- Guardar el ticket y enviar el mensaje no es una operación atómica: si la aplicación cae entre ambos pasos, se pierde el aviso. En producción se usa un *transactional outbox*.
- SQS puede entregar un mensaje dos veces, y entonces llegarán dos correos. Evitarlo exige recordar qué mensajes ya se procesaron.
- Si se resuelve un ticket justo al vencer, el recordatorio puede salir igualmente: el worker no consulta el estado.
- Volver a abrir un ticket no reprograma su recordatorio.

**Referencias:** [Lambda con SQS](https://docs.aws.amazon.com/lambda/latest/dg/with-sqs.html) · [Tipos de schedule](https://docs.aws.amazon.com/scheduler/latest/UserGuide/schedule-types.html) · [Políticas de SES](https://docs.aws.amazon.com/ses/latest/dg/control-user-access.html) · [Sandbox de SES](https://docs.aws.amazon.com/ses/latest/dg/request-production-access.html) · [OIDC en GitHub Actions](https://docs.github.com/en/actions/security-for-github-actions/security-hardening-your-deployments/configuring-openid-connect-in-amazon-web-services)
