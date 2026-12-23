# Sesión 04 — Eventos y operación

**7 de enero de 2027 | 18:00–20:00 h (Guadalajara) | Alejandro Zárate · Datzin**

[Presentación en PDF](04-eventos-y-operacion.pdf) · [Original editable](https://chatgpt.com/space/page_9643234300c8819194f3d77c98110817)

Guion editable de la presentación, con el contenido y las notas del instructor. Los diagramas se describen como relaciones lógicas; la composición visual se conserva en el PDF. Los ejemplos de CLI y Terraform son material didáctico, no un laboratorio ya validado.

## 01. Eventos y operación

*SQS, Lambda, SES, EventBridge Scheduler y CloudWatch*


**Notas del instructor**

- Cerrar el taller con la arquitectura completa. CI/CD será una demo corta, no una quinta implementación de infraestructura.

---

## 02. El ticket no debería esperar al correo

*Separaremos la respuesta HTTP del procesamiento de notificaciones*

### Síncrono

- **Crear ticket**: Escribe la solicitud en PostgreSQL.
- **Enviar correo**: La petición espera al servicio de correo.
- **Fallo externo**: La experiencia del usuario puede verse afectada.

### Asíncrono

- **Crear ticket**: Guarda y confirma la operación.
- **Publicar evento**: SQS recibe el trabajo de correo.
- **Procesar**: Lambda consume el mensaje y llama a SES.


> El usuario recibe respuesta sin esperar a que termine el correo.

**Notas del instructor**

- La escritura en RDS y la publicación en SQS no son atómicas. En este taller mostrar tratamiento explícito del error; en producción valorar outbox transaccional.
- Las colas no eliminan fallos; hacen necesario observar reintentos y duplicados.

---

## 03. Arquitectura de notificaciones

*Flujo de tickets existente y dos orígenes de mensajes*

ECS/API y EventBridge Scheduler → SQS → Lambda → SES. SQS deriva mensajes fallidos a DLQ; Lambda publica logs y métricas en CloudWatch.

**Componentes:**

- **ECS / API**: Guarda ticket y publica
- **Scheduler**: Vencimiento programado
- **Amazon SQS**: Cola de notificaciones
- **AWS Lambda**: Worker de correo
- **Amazon SES**: Entrega al destinatario
- **DLQ**: Mensajes fallidos
- **CloudWatch**: Logs, métricas y alarmas

> SQS desacopla productores y consumidores. Scheduler envía mensajes al vencimiento.

**Notas del instructor**

- Para la práctica, programar una notificación one-time por ticket con fecha de vencimiento y destino SQS. Cancelar el schedule al resolver en API; la carrera cerca del vencimiento puede causar un recordatorio tardío. En producción, verificar estado vigente antes de enviar.
- La Lambda worker puede correr fuera de la VPC porque solo consume SQS y usa SES.

**Fuentes**

- https://docs.aws.amazon.com/scheduler/latest/UserGuide/schedule-types.html
- https://docs.aws.amazon.com/lambda/latest/dg/with-sqs.html

---

## 04. Mensajes, reintentos y correo

*Un flujo pequeño con fallos manejables*

- **SQS — Cola estándar**: Mensaje con tipo, ticket_id y destinatario de prueba.
- **Lambda — Event source mapping**: Consume lotes. Puede recibir un mensaje más de una vez.
- **DLQ — Cola de fallos**: Aísla mensajes que superan los intentos configurados.
- **SES — Correo de prueba**: Verificar remitente y receptor si la cuenta está en sandbox.

> Diseña el consumidor para tolerar duplicados y observar fallos.

**Notas del instructor**

- Ajustar visibility timeout a la Lambda; AWS recomienda al menos seis veces su timeout. Poder reintentar sin efectos repetidos requiere idempotencia; no ofrecer garantía de correo exactamente una vez.
- SES sandbox solo permite destinatarios verificados o simulador. Verificar remitente y receptor antes de clase, no depender de aprobación de acceso a producción.

**Fuentes**

- https://docs.aws.amazon.com/lambda/latest/dg/services-sqs-configure.html
- https://docs.aws.amazon.com/ses/latest/dg/request-production-access.html

---

## 05. Recordatorios y observabilidad

*Programar trabajo futuro y comprobar que sí ocurrió*

### EventBridge Scheduler

- **Al crear el ticket**: Crea un schedule one-time para due_at.
- **Al llegar la fecha**: Scheduler publica un mensaje en SQS.
- **Al resolver**: Cancelar el schedule si aún existe.

### CloudWatch

- **Logs**: Revisar errores de ECS y Lambda.
- **Métricas**: Cantidad de mensajes disponibles y edad de cola.
- **Alarma**: Observar mensajes en DLQ o errores de Lambda.


> Para la demo, usar un vencimiento cercano y verificar el mensaje.

**Notas del instructor**

- Usar ActionAfterCompletion DELETE en el schedule de una sola ejecución, cuando corresponda. Scheduler requiere un execution role autorizado para SQS.
- SQS, Lambda, CloudWatch y Scheduler deben configurarse en la región acordada.
- La cancelación por resolución debe tolerar que el schedule ya se haya eliminado.

**Fuentes**

- https://docs.aws.amazon.com/scheduler/latest/UserGuide/managing-targets.html
- https://docs.aws.amazon.com/scheduler/latest/UserGuide/schedule-types.html
- https://docs.aws.amazon.com/AmazonCloudWatch/latest/monitoring/WhatIsCloudWatch.html

---

## 06. Laboratorio en AWS Console

*65 min de práctica guiada*

1. **SES**: Verifica identidades de correo de prueba.
2. **SQS + DLQ**: Crea colas y política de redrive; publica un mensaje manual.
3. **Lambda**: Crea la función de correo, rol y event source mapping.
4. **Scheduler**: Programa una ejecución única con destino SQS.
5. **CloudWatch**: Consulta log de Lambda y métricas de cola.
6. **Aplicación**: Crea ticket con fecha de prueba y observa notificación/recordatorio.

> Provoca un error controlado para observar reintentos y luego corrígelo.

**Notas del instructor**

- Preparar el cambio de aplicación para publicar a SQS y gestionar schedules, más el código Lambda. Probar con datos ficticios.
- Demo de error: destinatario de prueba no válido o función de test que lanza excepción; usar cola de laboratorio para no afectar otros sistemas.

---

## 07. AWS CLI: seguir un mensaje

*15 min para enviar un evento de prueba y observar el worker*

```bash
aws sqs send-message \
  --queue-url <QUEUE_URL> \
  --message-body file://mensaje.json

aws logs tail /aws/lambda/<FUNCTION> \
  --since 10m
```

**Qué revisar**

- MessageId devuelto por SQS.
- Logs de ejecución de Lambda.
- Resultado de SES o mensaje aislado en DLQ.

> El log no debe contener credenciales ni contenido sensible.

**Notas del instructor**

- Preparar mensaje.json con el esquema esperado por la función: tipo, ticket_id y destinatario verificado. Sustituir QUEUE_URL y FUNCTION.
- El CLI puede enviar el mismo trabajo sin pasar por la API, útil para diagnóstico del laboratorio.

**Fuentes**

- https://docs.aws.amazon.com/cli/latest/reference/sqs/send-message.html
- https://docs.aws.amazon.com/cli/latest/reference/logs/tail.html

---

## 08. Terraform: eventos y operación

*20 min para mostrar cómo versionamos la infraestructura de eventos*

```hcl
# Recursos del laboratorio
aws_sqs_queue
aws_lambda_function
aws_lambda_event_source_mapping
aws_iam_role
aws_cloudwatch_log_group
aws_cloudwatch_metric_alarm
```

**Qué automatizamos**

- Colas, roles y event source mapping.
- Configuración y alarmas de CloudWatch.
- Rol Scheduler; schedules por ticket desde la API.

> No guardes valores de secretos ni archivos de estado en Git.

**Notas del instructor**

- La lista es ilustrativa. El recurso schedule de cada ticket lo gestiona en runtime el backend; IaC administra infraestructura estable y permisos.
- Verificar el plan, dependencias, y el empaquetado de Lambda antes de aplicar en un entorno de demostración.

**Fuentes**

- https://developer.hashicorp.com/terraform/cli/commands/plan

---

## 09. De operación manual a CI/CD

*Demostración breve de cómo se automatiza publicar una nueva versión*

GitHub → GitHub Actions → ECR → ECS. Los cambios de infraestructura usan un ciclo de revisión separado.

**Componentes:**

- **GitHub**: Commit y pruebas
- **GitHub Actions**: Build + autenticación OIDC
- **ECR**: Imagen con tag único
- **ECS**: Nueva task revision

Infraestructura: Terraform plan y revisión de cambios, de forma separada del despliegue de imagen.

> Demo conceptual: no requiere implementar el pipeline durante la sesión.

**Notas del instructor**

- Explicar OIDC para evitar claves AWS permanentes en GitHub. El role trust policy debe limitar repositorio y branch/environment.
- Pipeline futuro: pruebas, build, push, registrar task definition y actualizar servicio; comprobar despliegue y salud.

**Fuentes**

- https://docs.github.com/en/actions/security-for-github-actions/security-hardening-your-deployments/configuring-openid-connect-in-amazon-web-services

---

## 10. Evaluación y cierre del curso

*Examen en Google Forms y demostración de una aplicación funcional*

### Evidencia del laboratorio

- [ ] User crea ticket y sube adjunto
- [ ] IT responde y resuelve el ticket
- [ ] Correo y recordatorio procesados
- [ ] Logs y recursos identificados en AWS

### Control de costos

- Completa el examen y guarda la evidencia antes de eliminar recursos.
- Eliminar ECS, ALB, CloudFront, RDS, S3, colas, Lambda y recursos auxiliares si ya no se necesitan.
- Destruir solo el entorno administrado por Terraform. Revisar recursos manuales por separado.

> Aprendizaje final: identificar cada servicio, usarlo manualmente y automatizar su infraestructura.

**Notas del instructor**

- La limpieza debe hacerse en orden de dependencias: detener tráfico y servicios, eliminar distribución tras deshabilitarla, revisar snapshots/volúmenes/objetos, roles y schedules. No borrar recursos ajenos.
- Confirmar consumo final en Billing. Los presupuestos son alertas, no un límite estricto de gasto.
- La evaluación será responsabilidad del instructor en Google Forms; no inventar una calificación o porcentaje de aprobación.

---
