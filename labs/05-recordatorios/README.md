# 05 · Recordatorios programados

**Objetivo:** reemplazar cron por un horario individual por ticket, y hacer que el worker compruebe el ticket antes de recordar.

![Transición 04 → 05](../../docs/presentaciones/ampliadas/arquitectura/10%20-%2004%20a%2005%20Transicion.png)

![Estado 05](../../docs/presentaciones/ampliadas/arquitectura/11%20-%2005%20Arquitectura%20-%20Recordatorios.png)

## La decisión

**Problema.** Cron pregunta a la base cada minuto, haya o no tickets vencidos. Es el último proceso que ata la aplicación a un único servidor: con dos réplicas, dos cron harían el mismo trabajo dos veces.

**Alternativas.** Dejar cron, con un bloqueo para que solo corra una copia: suficiente con poco volumen y cuando un minuto de retraso no importa. Un lote periódico, si los avisos se pueden agrupar. Step Functions no: es demasiado para esperar una fecha.

**Decisión.** EventBridge Scheduler: al crear un ticket, la aplicación programa **un horario de una sola vez** que, al vencer, deja el mensaje `ticket_due` en la misma cola SQS. Al resolver el ticket, lo cancela. Es Scheduler, no un bus de eventos de EventBridge.

| Ganamos | Asumimos |
|---|---|
| Ningún proceso periódico ni coordinación entre réplicas. | Precisión de un minuto, no de segundos. |
| El recordatorio sale aunque la aplicación esté caída. | Cuotas y costo por invocación. |
| Se reutilizan la cola, la función y la DLQ de la etapa 04. | Cancelar compite con un mensaje que ya salió: hay que revalidar. |

**La carrera.** IT resuelve un ticket en el mismo instante en que vence. El horario ya se disparó y el mensaje está en la cola: cancelarlo no lo recupera. Por eso el worker **consulta el ticket en RDS** antes de enviar y descarta el recordatorio de un ticket resuelto. Con esa misma conexión anota cada `event_id` enviado y descarta los duplicados que SQS pueda entregar.

**Lambda y la VPC.** Lambda se ejecuta fuera de nuestra red. Para llegar a RDS le damos interfaces de red en las subnets privadas. Desde ahí no tiene IP pública, y aún debe llamar a SES y a Secrets Manager, que están fuera de la VPC. Usamos un **NAT gateway**, que cobra por hora. La alternativa son *VPC endpoints* de tipo interfaz, uno por servicio, que también cobran por hora; conviene comparar ambos según cuántos servicios necesites.

## Antes de empezar

- [Etapa 04](../04-notificaciones/) completa: los correos salen por SQS, Lambda y SES.
- `TICKET_DUE_MINUTES=5` en el `.env` de la instancia.

## Consola

### 1. Grupo y horario de prueba

**EventBridge → Scheduler → Schedule groups → Create**: `it-tickets`.

Después, **Schedules → Create schedule**:

| Campo | Valor |
|---|---|
| Name / Group | `prueba` / `it-tickets` |
| Occurrence | One-time, dentro de 3 minutos; revisa la zona horaria |
| Flexible time window | Off |
| Target | Amazon SQS → SendMessage → `it-tickets-notifications` |
| Message | `{"type": "ticket_due", "event_id": "prueba-3", "ticket_id": 1, "recipient": "<TU_CORREO>"}` |
| Action after completion | DELETE |
| Execution role | **Create new role** |

Anota el ARN del rol creado: la aplicación lo reutilizará. Continúa mientras llega el recordatorio.

### 2. Salida a internet para las subnets privadas

1. **VPC → NAT gateways → Create**: nombre `it-tickets`, una subnet **pública**, conectividad Public y **Allocate Elastic IP**.
2. **VPC → Route tables**: en cada tabla de las subnets privadas, **Edit routes → Add route** `0.0.0.0/0` → el NAT gateway.

Las subnets siguen siendo privadas: nadie puede iniciar una conexión hacia ellas. Solo pueden salir.

### 3. Conectar el worker con la base

**Security group.** EC2 → Security Groups → Create: `it-tickets-worker`, VPC del taller, sin reglas de entrada. Después, en `it-tickets-db`, agrega una regla PostgreSQL (5432) con origen `it-tickets-worker`.

**Permisos.** En el rol de la función `it-tickets-worker`, agrega la política administrada `AWSLambdaVPCAccessExecutionRole` y una política en línea para leer el secreto:

```json
{
  "Version": "2012-10-17",
  "Statement": [{
    "Effect": "Allow",
    "Action": "secretsmanager:GetSecretValue",
    "Resource": "<SECRET_ARN>"
  }]
}
```

**Red.** Lambda → `it-tickets-worker` → **Configuration → VPC → Edit**: la VPC del taller, las dos subnets **privadas** y el security group `it-tickets-worker`.

**Variables.** Agrega en **Environment variables**:

| Variable | Valor |
|---|---|
| `DB_HOST` | Endpoint de RDS |
| `DB_NAME` | `tickets` |
| `DB_SECRET_ARN` | ARN del secreto |
| `PGSSLMODE` | `require` |

Con `DB_HOST` definido, el mismo código empieza a consultar la base. No cambió el zip.

### 4. Conectar la aplicación

**Permisos.** Agrega esta política en línea al rol `it-tickets-ec2` y nómbrala `it-tickets-reminders`:

```json
{
  "Version": "2012-10-17",
  "Statement": [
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

**Corte.** En la instancia, detén cron, deja `COMPOSE_PROFILES` vacío y agrega el grupo y el rol en `.env`:

```bash
cd app
docker compose stop cron
nano .env
```

```bash
COMPOSE_PROFILES=
SCHEDULE_GROUP=it-tickets
SCHEDULER_ROLE_ARN=<ARN_DEL_ROL_DE_SCHEDULER>
```

```bash
docker compose up -d
docker compose ps
```

Quedan dos contenedores: `web` y `app`. **El servidor ya no guarda datos ni ejecuta trabajos propios**: eso es lo que permitirá duplicarlo en la etapa 06.

> Los tickets creados antes del corte no tienen horario: cron ya no los vigila y Scheduler no los conoce. En una migración real hay que crear los horarios pendientes antes de apagar cron, y no dejar los dos activos sin deduplicación.

### 5. Prueba

1. Como User, crea **dos** tickets.
2. En **Scheduler → Schedules** aparecen `ticket-<ID>` para ambos.
3. Como IT, resuelve uno: su horario desaparece.
4. A los 5 minutos llega el recordatorio **solo del otro**, y su horario se borra solo.

Ahora fuerza la carrera. Envía a mano el recordatorio del ticket **resuelto**, como si Scheduler lo hubiera disparado justo antes de cancelarse:

```bash
QUEUE_URL=$(aws sqs get-queue-url --queue-name it-tickets-notifications --query QueueUrl --output text)
aws sqs send-message --queue-url "$QUEUE_URL" \
  --message-body '{"type": "ticket_due", "event_id": "ticket_due:<ID_RESUELTO>", "ticket_id": <ID_RESUELTO>, "recipient": "<TU_CORREO>"}'
aws logs tail /aws/lambda/it-tickets-worker --since 5m
```

No llega ningún correo y el log dice `"result": "stale"`. Repite el envío con el ticket que ya recibió su recordatorio: el log dice `"result": "duplicate"`.

## AWS CLI

```bash
aws scheduler list-schedules --group-name it-tickets \
  --query 'Schedules[].{Nombre:Name,Estado:State}' --output table

aws scheduler get-schedule --group-name it-tickets --name ticket-<ID> \
  --query '{Cuando:ScheduleExpression,Zona:ScheduleExpressionTimezone,Destino:Target.Arn,AlTerminar:ActionAfterCompletion}'

aws lambda get-function-configuration --function-name it-tickets-worker \
  --query '{Subnets:VpcConfig.SubnetIds,Grupos:VpcConfig.SecurityGroupIds}'
```

## Terraform

[`terraform/`](terraform/) crea el grupo, el rol de Scheduler, la política de la aplicación, el NAT gateway con su ruta y el security group del worker. **Terraform administra lo estable; la aplicación crea un horario por ticket.** Si los horarios estuvieran en Terraform, habría que aplicar cambios con cada solicitud.

```bash
cd labs/05-recordatorios/terraform
terraform init
terraform apply
terraform output -raw env
```

La función vive en la capa de la etapa 04. Esta capa le entrega la conexión con la base, y se vuelve a aplicar la anterior:

```bash
terraform output -json stage04_tfvars > ../../04-notificaciones/terraform/etapa05.auto.tfvars.json

cd ../../04-notificaciones/terraform
terraform apply
```

El plan debe **modificar** la función y su rol, sin recrear las colas. Agrega las líneas de `env` al `.env` de la instancia y sigue el **corte** del paso 4.

## Comprobación

- [ ] La instancia ejecuta solo `web` y `app`.
- [ ] Cada ticket nuevo tiene su horario, y resolverlo lo elimina.
- [ ] Llega el recordatorio del ticket abierto y no el del resuelto.
- [ ] El recordatorio enviado a mano de un ticket resuelto se descarta como `stale`.
- [ ] Un mensaje repetido se descarta como `duplicate`.

## Volver atrás

Agrega `cron` a `COMPOSE_PROFILES`, borra `SCHEDULE_GROUP` y `SCHEDULER_ROLE_ARN` del `.env` y ejecuta `docker compose up -d`. Elimina antes los horarios pendientes (borrar el grupo los borra todos); si no, cron y Scheduler avisarán del mismo ticket. El worker descartaría el segundo como duplicado, pero no conviene depender de eso.

## Costo y limpieza

El **NAT gateway cobra por hora y por dato procesado**, y su Elastic IP también: es lo más caro de esta etapa, aunque no pase tráfico. Scheduler cobra por invocación; aquí, nada apreciable. Consulta la [tabla de costos](../preparacion/README.md#cuánto-cuesta).

Si vas a pausar varios días, elimina el NAT gateway y libera su Elastic IP; los correos dejarán de salir hasta que lo vuelvas a crear y actualices la ruta.

Para eliminar la etapa: grupo de horarios, rol de Scheduler, configuración de VPC de la función, NAT gateway, Elastic IP y security group `it-tickets-worker`. Con Terraform, quita antes `etapa05.auto.tfvars.json` de la capa 04, aplícala y después `terraform destroy` aquí.

## Problemas frecuentes

| Síntoma | Causa y solución |
|---|---|
| No aparece el horario | Busca `Could not schedule the reminder` con `docker compose logs app`. Suele ser `iam:PassRole` o el nombre del grupo. |
| El horario se ejecuta y no llega nada | El rol de Scheduler no puede escribir en la cola, o su *trust policy* apunta a otro grupo. |
| La función agota el tiempo (`Task timed out`) | No tiene salida a internet: revisa la ruta `0.0.0.0/0` al NAT gateway en las subnets **privadas**, y que la función use esas subnets. |
| `connection timed out` hacia RDS | Falta la regla 5432 desde `it-tickets-worker` en `it-tickets-db`. |
| `AccessDenied` al leer el secreto | Falta la política del secreto en el rol de la función. |
| `not authorized to perform: ec2:CreateNetworkInterface` | Falta `AWSLambdaVPCAccessExecutionRole` en el rol de la función. |

**Límites de esta etapa**

- Si el proceso cae entre guardar el ticket y crear el horario, ese ticket no tendrá recordatorio. Es la misma ventana que con la cola; la solución es la misma, un *outbox*.
- Si la función muere entre enviar el correo y anotar el `event_id`, el reintento lo repite.

**Referencias:** [Tipos de horario](https://docs.aws.amazon.com/scheduler/latest/UserGuide/schedule-types.html) · [Borrado al completar](https://docs.aws.amazon.com/scheduler/latest/UserGuide/managing-schedule-delete.html) · [Lambda en una VPC](https://docs.aws.amazon.com/lambda/latest/dg/configuration-vpc.html) · [Lambda con SQS](https://docs.aws.amazon.com/lambda/latest/dg/with-sqs.html)

**Siguiente:** [06 · Cómputo replicado](../06-escalamiento/).
