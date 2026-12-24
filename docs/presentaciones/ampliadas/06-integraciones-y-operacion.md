# Integraciones y operación

Datzin · Alejandro Zárate

Bloque 6 · API Gateway, Lambda, observabilidad y decisiones de cierre

Cada apartado corresponde a una diapositiva. Las láminas de V3 son el diseño objetivo del taller, no prueba de implementación.

---

## 61 · Integraciones y operación

API Gateway, Lambda, observabilidad y decisiones de cierre

**Notas para instructor**

Presentar el bloque en relación con la evolución del proyecto. La duración no está fijada; adaptar la demostración y el ejercicio al grupo.

---

## 62 · ¿Cuándo agregar API Gateway?

El sistema ya tiene FastAPI tras ALB. Solo agregamos otro punto de entrada para un requisito distinto

**Caso externo**
Un sistema de monitoreo necesita crear tickets automáticamente sin entrar a la UI.

**API Gateway**
Publica contrato de integración, autenticación según tipo de API, throttling y métricas.

**Lambda de entrada**
Valida/transforma evento si hace falta y entrega a SQS de integraciones.

**Procesamiento**
Consumidor aplica dominio y crea ticket. 202 significa recibido/aceptado, no ticket persistido.

**Decisión / idea clave:** Si hay una sola integración pequeña, un endpoint autenticado de FastAPI puede bastar.

**Notas para instructor**

Un mapping directo API Gateway→SQS puede eliminar Lambda si la transformación y autenticación son suficientes. HTTP API y REST API ofrecen capacidades distintas. Revisar límites y costos; el consumidor debe tener estrategia de idempotencia y manejo de conexiones DB.

**Fuentes oficiales**

- https://docs.aws.amazon.com/apigateway/latest/developerguide/welcome.html
- https://docs.aws.amazon.com/decision-guides/latest/decision-guides/sns-or-sqs-or-eventbridge.html

---

## 63 · 20 - 09 a 10 Transicion



![20 - 09 a 10 Transicion](arquitectura/20%20-%2009%20a%2010%20Transicion.png)

**Notas para instructor**

Agregar API dedicada para integraciones sin reescribir el frontend ni backend principal. La cola aísla ráfagas de alertas.

---

## 64 · 21 - 10 Arquitectura - Integraciones



![21 - 10 Arquitectura - Integraciones](arquitectura/21%20-%2010%20Arquitectura%20-%20Integraciones.png)

**Notas para instructor**

Arquitectura objetivo del taller: conservar API web en ECS, usar Lambda para trabajo puntual e integración. Estado externo y entradas separadas. Probar cada ruta y separar operaciones por permisos.

---

## 65 · Operación: saber qué está pasando

Observabilidad y auditoría tienen objetivos distintos

| Servicio | Qué es | Cuándo usarlo | Trade-off |
|---|---|---|---|
| ![AWS CloudWatch](iconos/cloudwatch.png) CloudWatch | Logs, métricas y alarmas | Errores HTTP/Lambda, backlog SQS, CPU | Retención, cardinalidad y costo |
| ![AWS CloudTrail](iconos/cloudtrail.png) CloudTrail | Registro de acciones API AWS | Quién modificó SG, rol o recurso | No reemplaza logs de negocio |
| ![AWS AWS Budgets](iconos/budgets.png) AWS Budgets | Presupuestos y alertas de gasto | Avisar antes de superar objetivo | No es un límite inmediato de gasto |
| ![AWS Cost Explorer](iconos/costexplorer.png) Cost Explorer | Explorar y agrupar costos | Identificar EC2, RDS, NAT, logs | Datos con retraso; etiquetar recursos |

**Decisión / idea clave:** Monitorear resultados del negocio y salud de dependencias, no solo CPU.

**Notas para instructor**

Definir log correlacionado por ticket/event_id sin datos sensibles. Alertar 5xx, latencia p95, errores y cola/dlq, conexiones DB y costos. CloudTrail distingue eventos de administración y datos. AWS Budgets puede ejecutar acciones configuradas, pero no garantiza cortar todo el gasto.

**Fuentes oficiales**

- https://docs.aws.amazon.com/wellarchitected/latest/framework/welcome.html
- https://docs.aws.amazon.com/cost-management/latest/userguide/budgets-managing-costs.html
- https://docs.aws.amazon.com/AmazonCloudWatch/latest/monitoring/WhatIsCloudWatch.html
- https://docs.aws.amazon.com/awscloudtrail/latest/userguide/cloudtrail-user-guide.html

---

## 66 · FinOps: ¿por qué se cobra cada componente?

El precio depende de región, uso y modalidad. Evitar presupuestos fijos sin cotizar

**Cómputo y DB**
EC2 por tiempo/tipo, Fargate por recursos-tiempo, RDS por capacidad/almacenamiento; Lambda por solicitudes/duración según modalidad.

**Servicios por uso**
S3 almacena y atiende solicitudes; SQS y SES cobran según operaciones/uso. CloudFront y API Gateway dependen de tráfico/solicitudes.

**Costos olvidados**
ALB, NAT Gateway, IP públicas, endpoints, snapshots, datos salientes y retención de logs pueden seguir cobrando.

**Control**
Presupuesto y alertas, tags, calculadora, inventario de recursos, plan de cleanup y verificación posterior.

**Decisión / idea clave:** Para un taller, no dejar ALB, NAT, DB, caché o tareas permanentes sin necesidad.

**Notas para instructor**

No prometer capa gratuita. Revisar términos de cuenta, región y precios en AWS Pricing Calculator antes de impartir. Un EC2 detenido puede mantener costos EBS; borrar recursos con cuidado, respetando backups. Usar presupuesto por cuenta del participante.

**Fuentes oficiales**

- https://docs.aws.amazon.com/cost-management/latest/userguide/budgets-managing-costs.html
- https://calculator.aws/

---

## 67 · Consola, CLI, Terraform: tres niveles de trabajo

Aprender primero qué recurso se necesita, después automatizarlo

**Consola**
Descubrir parámetros, dependencias, estados, errores y recursos creados.

**AWS CLI**
Repetir operaciones, inspeccionar recursos, depurar perfiles y permisos.

**Terraform**
Versionar infraestructura declarativa; plan, apply, cambios y destrucción controlada.

**Aplicación / SDK**
Crear recursos de negocio dinámicos (por ejemplo, schedules por ticket) desde el código cuando corresponda.

**Decisión / idea clave:** Automatizar infraestructura, pero no todo estado de negocio con Terraform.

**Notas para instructor**

No asumir que Terraform puede importar recursos creados manualmente sin preparar state e imports. Usar entorno aislado o importar según plan. Revisar terraform plan y destroy, proteger state, no almacenar secretos ni credenciales en repo.

---

## 68 · ¿Hasta qué etapa conviene llegar?

La arquitectura objetivo sirve para aprender; la mejor arquitectura real depende de necesidades

**Pequeña app interna**
EC2 con Compose puede bastar. Externalizar datos si la recuperación o operación lo amerita.

**Carga creciente**
RDS/S3 y réplicas de cómputo mejoran sustitución; usar caché solo si hay beneficio medido.

**Trabajo intermitente**
SQS y Lambda cuando hay tareas cortas y necesidad de desacoplar; workers persistentes si conviene.

**Producto con varios consumidores**
Edge, identidad administrada e integraciones separadas si hay necesidades de despliegue, autenticación o entrada independiente.

**Decisión / idea clave:** No hay un nivel obligatorio de cloud native. Cada servicio adicional tiene un precio operativo.

**Notas para instructor**

Pedir que justifiquen una etapa que NO implementarían. Comparar costo, tiempo de mantenimiento, seguridad, escalado, confiabilidad y dependencia del proveedor. La V3 es una ruta para enseñar, no una prescripción universal.

**Fuentes oficiales**

- https://docs.aws.amazon.com/wellarchitected/latest/framework/welcome.html
- https://docs.aws.amazon.com/decision-guides/latest/decision-guides/choosing-aws-compute-service.html
- https://docs.aws.amazon.com/decision-guides/latest/decision-guides/databases-on-aws-how-to-choose.html
- https://docs.aws.amazon.com/decision-guides/latest/decision-guides/sns-or-sqs-or-eventbridge.html

---

## 69 · Validación final del proyecto

Evaluar funcionamiento y criterio arquitectónico

**Funcional**
User crea ticket con adjunto. IT resuelve. Correo y vencimiento funcionan. Integración externa encola y procesa.

**Seguridad**
Sin bucket público, roles de mínimo privilegio, autorización por ticket, secretos fuera del repo.

**Resiliencia**
Reemplazar task sin perder datos; simular error de consumidor y revisar DLQ/alarma.

**Explicación y cleanup**
Examen en Google Forms, explicar una decisión y alternativa, comprobar costos y desmantelar recursos.

**Decisión / idea clave:** Un despliegue exitoso y decisiones justificadas valen más que memorizar siglas.

**Notas para instructor**

Evaluación prevista: Google Forms y aplicación desplegada exitosa. Los ejercicios de seguridad y resiliencia sirven como evidencia complementaria; no cambiar la evaluación formal sin validación del instructor.

---

## 70 · Referencias para seguir aprendiendo

Documentación oficial y guías de decisión AWS

**Fundamentos y arquitectura**
AWS Overview, Shared Responsibility y Well-Architected Framework.

**Guías de decisión**
AWS Compute, Databases, SQS/SNS/EventBridge y servicios de almacenamiento.

**Operación**
AWS Cost Management, Lambda con SQS, Cognito, CloudFront, ECS y RDS.

**Material del curso**
V3 de arquitectura y documentos de decisiones del gestor IT Tickets.

**Decisión / idea clave:** Consultar la documentación y la región antes de cada nueva edición del curso.

**Notas para instructor**

Las notas del deck y los Markdown contienen los enlaces por diapositiva. Iconos: AWS Architecture Icons, distribución empaquetada por diagrams 0.25.1; no se afirma que sean el último release.

**Fuentes oficiales**

- https://docs.aws.amazon.com/whitepapers/latest/aws-overview/
- https://aws.amazon.com/compliance/shared-responsibility-model/
- https://docs.aws.amazon.com/wellarchitected/latest/framework/welcome.html
- https://docs.aws.amazon.com/decision-guides/latest/decision-guides/choosing-aws-compute-service.html
- https://docs.aws.amazon.com/decision-guides/latest/decision-guides/databases-on-aws-how-to-choose.html
- https://aws.amazon.com/products/databases/
- https://docs.aws.amazon.com/decision-guides/latest/decision-guides/sns-or-sqs-or-eventbridge.html
- https://aws.amazon.com/products/storage/
- https://aws.amazon.com/architecture/icons/

---
