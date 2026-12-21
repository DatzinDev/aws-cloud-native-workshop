# 04 · Eventos y operación

**Objetivo:** desacoplar las tareas de notificación y operar el sistema.

- SQS: mensajes de notificación y DLQ.
- Lambda y SES: consumir mensajes y enviar correos de prueba.
- EventBridge Scheduler: programar recordatorios y cancelar los de tickets resueltos.
- CloudWatch: logs, errores y métricas.
- Demostración de CI/CD.

**Checkpoint:** crear un ticket, probar la notificación y verificar un recordatorio.

Pendiente: integración asíncrona, plantillas y prueba real en AWS. Las cuentas SES nuevas requieren remitentes y destinatarios verificados.
