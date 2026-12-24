# Eventos y procesos asíncronos

Datzin · Alejandro Zárate

Bloque 3 · Reemplazar RabbitMQ, worker y cron sin convertir todo en funciones

Cada apartado corresponde a una diapositiva. Las láminas de V3 son el diseño objetivo del taller, no prueba de implementación.

---

## 27 · Eventos y procesos asíncronos

Reemplazar RabbitMQ, worker y cron sin convertir todo en funciones

**Notas para instructor**

Presentar el bloque en relación con la evolución del proyecto. La duración no está fijada; adaptar la demostración y el ejercicio al grupo.

---

## 28 · Síncrono, asíncrono y event-driven

Separar cuándo debe responder la API de cuándo se ejecuta el trabajo

**Síncrono**
El cliente espera la respuesta. Crear el ticket requiere validar y confirmar la transacción.

**Asíncrono**
La API encola una notificación; un consumidor la procesa después. Un fallo de email no bloquea la creación.

**Evento**
Un hecho de negocio ocurrió: TicketCreated. Distintos consumidores pueden reaccionar.

**Programación**
Un proceso se dispara a una fecha/hora: recordatorio de vencimiento. No es lo mismo que una cola.

**Decisión / idea clave:** La asincronía introduce latencia eventual y nuevas formas de fallo.

**Notas para instructor**

Explicar backpressure, duplicados y visibilidad. Comparar el flujo de ticket con envío SMTP inline. Un evento describe un hecho y un comando solicita trabajo; una implementación SQS puede transportar cualquiera de ambos.

---

## 29 · Mensajería: cola, tópico o bus

Escoger según quién recibe el mensaje y cómo se enruta

| Servicio | Qué es | Cuándo usarlo | Trade-off |
|---|---|---|---|
| ![AWS SQS](iconos/sqs.png) SQS | Cola de trabajo con consumidores | Un trabajo pendiente por procesar | Duplicados, visibilidad, orden según tipo |
| ![AWS SNS](iconos/sns.png) SNS | Publicación y suscripción (fan-out) | Distribuir mensaje a varias colas/consumidores | Gestionar suscripciones y fallos de entrega |
| ![AWS EventBridge](iconos/eventbridge.png) EventBridge | Bus y reglas de enrutamiento | Eventos desde dominios o servicios | Filtrado, entrega eventual, contratos |
| ![AWS Amazon MQ](iconos/mq.png) Amazon MQ | Broker administrado RabbitMQ/ActiveMQ | Migrar AMQP con menos cambios | Capacidad y semántica del broker |

**Decisión / idea clave:** Decisión: SQS para enviar correos; hoy no necesitamos fan-out ni un bus.

**Notas para instructor**

SQS Standard ofrece entrega al menos una vez y orden de mejor esfuerzo; FIFO ofrece orden por grupo y deduplicación bajo condiciones, pero el consumidor debe tolerar reintentos. Amazon MQ es alternativa si los exchanges/routing de RabbitMQ son esenciales.

**Fuentes oficiales**

- https://docs.aws.amazon.com/decision-guides/latest/decision-guides/sns-or-sqs-or-eventbridge.html
- https://docs.aws.amazon.com/amazon-mq/latest/developer-guide/welcome.html

---

## 30 · ¿Quién consume la cola?

Separar el mecanismo de mensajes del proceso que ejecuta el trabajo

| Servicio | Qué es | Cuándo usarlo | Trade-off |
|---|---|---|---|
| ![AWS Lambda](iconos/lambda.png) Lambda | Función invocada por evento | Correo breve y tráfico variable | Invocación estándar hasta 15 min; concurrencia |
| ![AWS ECS/Fargate](iconos/ecs.png) ECS/Fargate | Contenedor que ejecuta un worker | Proceso largo, conexiones o runtime especial | Costo durante ejecución, despliegue y escalado |
| ![AWS Worker en EC2](iconos/ec2.png) Worker en EC2 | Proceso permanente bajo nuestro control | Carga estable y host ya disponible | Parches, reinicios y capacidad |
| ![AWS Step Functions](iconos/step.png) Step Functions | Orquestar estados y pasos | Workflow con ramificaciones/reintentos | Modelo de estados y costo por modalidad |

**Decisión / idea clave:** Decisión: Lambda para la notificación breve, sin worker permanente.

**Notas para instructor**

No confundir Lambda (cómputo) con SQS. Lambda sondea la cola mediante event source mapping, recibe lotes, y el servicio elimina mensajes confirmados. Standard Lambda tiene límite de 15 minutos por invocación. Si un trabajo dura más, considerar ECS, Batch o workflow diseñado.

**Fuentes oficiales**

- https://docs.aws.amazon.com/decision-guides/latest/decision-guides/choosing-aws-compute-service.html
- https://docs.aws.amazon.com/lambda/latest/dg/with-sqs.html
- https://docs.aws.amazon.com/step-functions/latest/dg/welcome.html

---

## 31 · SQS y Lambda: ¿qué sucede si falla el correo?

La entrega no equivale a procesamiento exactamente una vez

**1. Confirmar ticket**
Guardar en RDS. Encolar un mensaje con event_id y ticket_id.

**2. Procesar**
Lambda recibe un lote; consulta lo necesario y solicita el envío a SES.

**3. Reintentar**
Si falla, el mensaje vuelve a ser visible tras timeout. Configurar reintentos y DLQ.

**4. Evitar duplicados**
Registrar procesamiento de forma idempotente. Monitorizar DLQ y edad de mensajes.

**Decisión / idea clave:** El commit y la publicación son operaciones distintas: considerar outbox si perder un evento importa.

**Notas para instructor**

El diseño didáctico puede publicar después del commit, explicando la ventana de pérdida. Outbox transaccional + relay ofrece estrategia más robusta. No prometer correo exactamente una vez: si SES acepta el envío y falla el registro, puede repetirse. Ajustar visibility timeout y respuestas parciales de lote.

**Fuentes oficiales**

- https://docs.aws.amazon.com/lambda/latest/dg/with-sqs.html
- https://docs.aws.amazon.com/AWSSimpleQueueService/latest/SQSDeveloperGuide/sqs-dead-letter-queues.html

---

## 32 · Enviar correo sin operar SMTP

Elegimos un servicio de envío; no una plataforma de notificaciones completa

| Servicio | Qué es | Cuándo usarlo | Trade-off |
|---|---|---|---|
| ![AWS SES](iconos/ses.png) SES | Servicio de email transaccional | Correo de ticket y recordatorio | Sandbox, cuotas, reputación, rebotes |
| ![AWS SNS](iconos/sns.png) SNS | Distribución a suscriptores | Alertas operativas simples, fan-out | Control de formato/entrega distinto |
| ![AWS SMTP propio](iconos/ec2.png) SMTP propio | Relay o servidor administrado por equipo | Control de infraestructura y reglas especiales | Reputación, antispam, parches y entrega |

**Decisión / idea clave:** Decisión: SES mediante Lambda; verificar identidades y sandbox antes del laboratorio.

**Notas para instructor**

SES sandbox limita destinos, salvo simulador y casos permitidos, hasta habilitar acceso de producción. Configurar identidad de envío, DKIM según dominio, monitorear rebotes y quejas. No depender de aprobación en tiempo real durante el curso; preparar ruta de validación con simulador.

**Fuentes oficiales**

- https://docs.aws.amazon.com/ses/latest/dg/request-production-access.html
- https://docs.aws.amazon.com/decision-guides/latest/decision-guides/sns-or-sqs-or-eventbridge.html

---

## 33 · 08 - 03 a 04 Transicion



![08 - 03 a 04 Transicion](arquitectura/08%20-%2003%20a%2004%20Transicion.png)

**Notas para instructor**

RabbitMQ, worker permanente y SMTP salen de EC2; se reemplazan por SQS, Lambda y SES. SQS mantiene el backlog independientemente de EC2.

---

## 34 · 09 - 04 Arquitectura - Notificaciones



![09 - 04 Arquitectura - Notificaciones](arquitectura/09%20-%2004%20Arquitectura%20-%20Notificaciones.png)

**Notas para instructor**

Validar crear ticket con SES disponible e indisponible, revisar DLQ y logs. Confirmar que la API no espera al correo.

---

## 35 · Cron, Scheduler o Step Functions

Elige el mecanismo según cómo se determina el momento de ejecución

| Servicio | Qué es | Cuándo usarlo | Trade-off |
|---|---|---|---|
| ![AWS EventBridge Scheduler](iconos/scheduler.png) EventBridge Scheduler | Programación única o recurrente | Un recordatorio a la fecha del ticket | Precisión de minuto, cuotas, cancelación |
| ![AWS EventBridge bus](iconos/eventbridge.png) EventBridge bus | Reglas que reaccionan a eventos | Cambio de estado o evento de otro sistema | No es un calendario por ticket |
| ![AWS Step Functions](iconos/step.png) Step Functions | Workflow con estados y esperas | Procesos de varios pasos y compensaciones | Estado y costo; exceso para un envío |
| ![AWS Cron / tarea periódica](iconos/ec2.png) Cron / tarea periódica | Programador local o job batch | Consulta vencidos si el volumen es bajo | Locks, duplicados y dependencia del host |

**Decisión / idea clave:** Decisión: Scheduler publica a SQS; reutilizamos el consumidor existente.

**Notas para instructor**

Scheduler soporta one-time, rate y cron, con precisión de 60 segundos. Si un ticket se cierra, cancelar el schedule, pero el consumidor debe revalidar estado porque el mensaje pudo salir antes. Usar rol para el target, política de reintentos y eliminar schedules vencidos si corresponde.

**Fuentes oficiales**

- https://docs.aws.amazon.com/scheduler/latest/UserGuide/what-is-scheduler.html
- https://docs.aws.amazon.com/scheduler/latest/UserGuide/schedule-types.html

---

## 36 · 10 - 04 a 05 Transicion



![10 - 04 a 05 Transicion](arquitectura/10%20-%2004%20a%2005%20Transicion.png)

**Notas para instructor**

Eliminamos cron de la VM. Scheduler es un servicio distinto de un event bus y activa la cola al momento previsto.

---

## 37 · 11 - 05 Arquitectura - Recordatorios



![11 - 05 Arquitectura - Recordatorios](arquitectura/11%20-%2005%20Arquitectura%20-%20Recordatorios.png)

**Notas para instructor**

No consultamos todos los tickets desde un cron permanente. Verificar el estado de ticket antes de notificar y poder reintentar.

---

## 38 · Práctica 03: probar el desacoplamiento

El éxito se comprueba simulando errores y recuperaciones

**Consola**
Crear SQS/DLQ, Lambda, SES y Scheduler. Vincular permisos y trigger.

**CLI**
Enviar mensaje de prueba, invocar Lambda y consultar schedules/atributos de cola.

**Terraform**
Declarar colas, políticas, función y event source mapping; después el grupo de horarios, su rol y la salida de red del worker.

**Evidencia**
Forzar error, observar reintento/DLQ, cancelar ticket antes del recordatorio y verificar que no se notifica.

**Decisión / idea clave:** Registrar y monitorear cola, errores de función y mensajes fallidos.

**Notas para instructor**

Guías: [labs/04-notificaciones](../../../labs/04-notificaciones/) y [labs/05-recordatorios](../../../labs/05-recordatorios/). El horario de cada ticket lo crea la aplicación por SDK; Terraform declara solo el grupo y los roles. En la 04 la función aún no consulta la base y puede repetir un correo; en la 05 se conecta a la VPC, revalida el ticket y descarta duplicados. Esa conexión necesita un NAT gateway, que cobra por hora.

---
