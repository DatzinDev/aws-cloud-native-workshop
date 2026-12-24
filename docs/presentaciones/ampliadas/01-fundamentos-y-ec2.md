# De Linux a cloud native con AWS

Datzin · Alejandro Zárate

Bloque 1 · Fundamentos, responsabilidad compartida y primer despliegue

Cada apartado corresponde a una diapositiva. Las láminas de V3 son el diseño objetivo del taller, no prueba de implementación.

---

## 01 · De Linux a cloud native con AWS

Fundamentos, responsabilidad compartida y primer despliegue

**Notas para instructor**

Presentar el bloque en relación con la evolución del proyecto. La duración no está fijada; adaptar la demostración y el ejercicio al grupo.

---

## 02 · ¿Qué vamos a aprender?

Una aplicación existente evoluciona sin cambiar su objetivo de negocio

**Punto de partida**
Un servidor propio con Linux, Docker Compose, PostgreSQL, Redis, RabbitMQ y una aplicación de tickets.

**Preguntas arquitectónicas**
¿Qué problema resuelve cada servicio? ¿Qué cambia en operación, seguridad, costos y código?

**Forma de trabajo**
Entender y desplegar en consola. Repetir con AWS CLI. Describir la infraestructura con Terraform.

**Meta**
Tomar decisiones justificadas y demostrar que los tickets siguen funcionando en cada etapa.

**Decisión / idea clave:** No es necesario usar todos los servicios de AWS en un único proyecto.

**Notas para instructor**

Pedir que describan cómo despliegan actualmente y quién atiende fallos. La evaluación debe comprobar la aplicación funcional y la comprensión de decisiones, no memorizar nombres.

---

## 03 · ¿Por qué migrar a cloud?

El beneficio depende de la carga, el costo y las responsabilidades del equipo

**On-prem: control y costo estable**
Hardware adquirido, red local y control del SO. Capacidad limitada al inventario; el equipo asume fallos y reemplazos.

**Cloud: capacidad bajo demanda**
Provisionar recursos en minutos, ajustar capacidad y usar infraestructura y servicios administrados.

**Cloud: costo y riesgos nuevos**
Pago por tiempo, volumen o solicitudes; red, egress, logs y recursos ociosos pueden elevar la factura.

**¿Cuándo no migrar?**
Latencia local, restricciones regulatorias, inversión existente o carga estable con costo marginal bajo.

**Decisión / idea clave:** Comparar TCO: infraestructura + operación + costo de indisponibilidad.

**Notas para instructor**

La nube no garantiza costos menores ni mayor disponibilidad. Contrastar gastos directos y tiempo del equipo, incluyendo compras, energía, licencias, mantenimiento y recuperación. Los servicios administrados cambian la estructura del costo.

**Fuentes oficiales**

- https://docs.aws.amazon.com/whitepapers/latest/aws-overview/
- https://docs.aws.amazon.com/wellarchitected/latest/framework/welcome.html

---

## 04 · Cloud native: diseñar para el cambio

La aplicación aprovecha características de la nube en lugar de depender de un servidor específico

**Rehost**
Mover tal cual: Linux en EC2. Mismo software, mismo modelo de operación.

**Replatform**
Sacar componentes operativos: base de datos, objetos, caché y colas como servicios administrados.

**Refactor**
Cambiar el comportamiento cuando el problema lo pide: eventos, consumidores independientes y autenticación externa.

**Criterio de diseño**
Componentes reemplazables, configuración externa, despliegue reproducible, automatización y tolerancia a fallos.

**Decisión / idea clave:** Un monolito modular en contenedores puede ser cloud native.

**Notas para instructor**

Explicar que microservicios, Kubernetes y serverless no son requisitos. Rehost, replatform y refactor son tres estrategias de migración, no las únicas. La progresión es didáctica, no obligatoria en producción.

**Fuentes oficiales**

- https://docs.aws.amazon.com/wellarchitected/latest/framework/welcome.html
- https://docs.aws.amazon.com/prescriptive-guidance/latest/migration-retiring-applications/migration-strategies.html

---

## 05 · ¿Qué administra AWS y qué administramos nosotros?

Responsabilidad compartida: cuanto más administrado el servicio, menos infraestructura operamos

**EC2**
AWS infraestructura física y virtualización. Nosotros: SO, parches, red, runtime, app, datos y backups.

**RDS / ECS Fargate**
AWS opera motor/plataforma según el servicio. Nosotros: configuración, versiones compatibles, permisos, esquema, código y resiliencia.

**Lambda / S3**
AWS maneja infraestructura y capacidad del servicio. Nosotros: código, políticas de acceso, datos, límites y errores.

**Responsabilidad que permanece**
Seguridad de la aplicación, clasificación de datos, mínimo privilegio, observabilidad, costos y pruebas de recuperación.

**Decisión / idea clave:** Administrado no significa seguro ni altamente disponible por defecto.

**Notas para instructor**

Ejemplo: una RDS pública con contraseña expuesta sigue siendo nuestra responsabilidad. Las responsabilidades concretas varían por servicio y modalidad. Aclarar que AWS no diseña las políticas de negocio.

**Fuentes oficiales**

- https://aws.amazon.com/compliance/shared-responsibility-model/
- https://docs.aws.amazon.com/wellarchitected/latest/framework/welcome.html

---

## 06 · Cómo se organiza AWS

Una cuenta contiene recursos en regiones, que tienen una o más zonas de disponibilidad

**Cuenta y región**
Límite de gobierno y facturación. La región determina ubicación, precios y disponibilidad de servicios.

**Availability Zone (AZ)**
Ubicación aislada dentro de una región. Distribuir en AZ distintas reduce dependencia de una sola ubicación.

**VPC y subred**
Red virtual de AWS. Una subred pertenece a una AZ; las rutas y gateways determinan conectividad.

**Security Groups**
Firewall con estado asociado al recurso. Permitir solo tráfico necesario: HTTPS a entrada, SQL solo desde la app.

**Decisión / idea clave:** Una VPC no es una EC2. Un servicio administrado puede estar fuera de la VPC.

**Notas para instructor**

Abrir consola: elegir región, ver VPC y AZ. Explicar subred pública por ruta al Internet Gateway y condiciones para tener dirección pública; una privada no tiene ruta directa al IGW. Security groups no reemplazan autorización de aplicación.

**Fuentes oficiales**

- https://docs.aws.amazon.com/whitepapers/latest/aws-overview/
- https://docs.aws.amazon.com/vpc/latest/userguide/what-is-amazon-vpc.html

---

## 07 · Identidad, acceso y secretos

Distinguir quién opera AWS, quién usa la aplicación y cómo se guardan sus credenciales

| Servicio | Qué es | Cuándo usarlo | Trade-off |
|---|---|---|---|
| ![AWS IAM](iconos/iam.png) IAM | Usuarios, roles y políticas AWS | Permisos para personas y workloads | Mal configurado concede acceso excesivo |
| ![AWS Secrets Manager](iconos/secrets.png) Secrets Manager | Guardar secretos con controles de acceso | Contraseña RDS; rotación configurada | Costo y dependencia de recuperación |
| ![AWS CloudTrail](iconos/cloudtrail.png) CloudTrail | Auditoría de acciones API | Investigar cambios en recursos | Retención y eventos de datos requieren diseño |
| ![AWS Cognito](iconos/cognito.png) Cognito | Identidad de usuarios de la app | Login y tokens de User Pools | No decide acceso a un ticket concreto |

**Decisión / idea clave:** En el primer despliegue, usa roles IAM; evita llaves AWS en el código.

**Notas para instructor**

No utilizar usuario root para tareas diarias. Configurar MFA y acceso temporal. Mostrar IAM policy, rol ligado a EC2 y CloudTrail Event history; hablar de Cognito después. Secrets Manager permite rotación cuando se configura y soporta el secreto.

**Fuentes oficiales**

- https://docs.aws.amazon.com/IAM/latest/UserGuide/introduction.html
- https://docs.aws.amazon.com/cognito/latest/developerguide/cognito-how-to-authenticate.html
- https://docs.aws.amazon.com/secretsmanager/latest/userguide/intro.html
- https://docs.aws.amazon.com/awscloudtrail/latest/userguide/cloudtrail-user-guide.html

---

## 08 · IT Tickets: escenario base

Ya existe un sistema funcional; migrarlo no exige reescribirlo

**User**
Crea y consulta sus tickets, adjunta archivos.

**IT**
Atiende tickets, cambia estado y resuelve.

**Procesos existentes**
Redis cachea consultas repetidas; RabbitMQ desacopla el envío de correo; worker y cron gestionan notificaciones y vencimientos.

**Prueba funcional**
Crear ticket con adjunto, listar según rol, resolver, comprobar notificación y recordatorio.

**Decisión / idea clave:** El comportamiento del producto se conserva durante la migración.

**Notas para instructor**

El estado base existe en el código: `docker compose up` levanta Nginx, la aplicación, PostgreSQL, Redis, RabbitMQ, worker, SMTP de pruebas y cron ([labs/00-monolito](../../../labs/00-monolito/)). Hacer visible que para un CRUD pequeño quizá Redis y RabbitMQ ni siquiera son necesarios. En este curso partimos de ellos para comparar.

---

## 09 · 01 - 00 Arquitectura - Monolito local



![01 - 00 Arquitectura - Monolito local](arquitectura/01%20-%2000%20Arquitectura%20-%20Monolito%20local.png)

**Notas para instructor**

Pedir al grupo identificar procesos que viven en la misma VM, estado persistente, puntos de fallo y puertos internos. Preguntar qué pasa si se pierde la máquina.

---

## 10 · Primer despliegue: dónde ejecutar la VM

EC2 es la opción con menos cambios para una aplicación que ya funciona en Linux

| Servicio | Qué es | Cuándo usarlo | Trade-off |
|---|---|---|---|
| ![AWS EC2](iconos/ec2.png) EC2 | Máquina virtual con control del SO | Rehost, agentes, configuración especial | Parches, capacidad y disponibilidad propia |
| ![AWS EBS](iconos/ebs.png) EBS | Volumen de bloques asociado a instancia | Disco de SO y volúmenes Docker | Ámbito de AZ; snapshots y ciclo de vida |
| ![AWS VPC](iconos/vpc.png) VPC | Red virtual aislada | Control de rutas y acceso a recursos | Red, DNS y conectividad se diseñan |

**Decisión / idea clave:** Decisión: EC2 + EBS, conservando Compose y el monolito.

**Notas para instructor**

Elegir AMI, tipo de instancia, volumen, security group y rol. EBS ofrece almacenamiento persistente pero confirmar delete-on-termination. Evitar exponer DB/Redis/RabbitMQ al internet. Una EC2 sigue siendo punto único de falla.

**Fuentes oficiales**

- https://docs.aws.amazon.com/decision-guides/latest/decision-guides/choosing-aws-compute-service.html
- https://docs.aws.amazon.com/ebs/latest/userguide/what-is-ebs.html

---

## 11 · 02 - 00 a 01 Transicion



![02 - 00 a 01 Transicion](arquitectura/02%20-%2000%20a%2001%20Transicion.png)

**Notas para instructor**

La VM cambia de ubicación. No reemplazamos ninguna tecnología ni exportamos Postgres a RDS todavía.

---

## 12 · 03 - 01 Arquitectura - Rehost EC2



![03 - 01 Arquitectura - Rehost EC2](arquitectura/03%20-%2001%20Arquitectura%20-%20Rehost%20EC2.png)

**Notas para instructor**

Validar tickets, adjuntos y correo. EC2, VPC y AWS tienen límites separados; EBS no debe confundirse con S3.

---

## 13 · Práctica 01: operar la primera instancia

Consola primero; aprender cómo se relacionan los recursos y luego repetir

**Consola**
Crear VPC, grupo de seguridad, rol IAM y EC2 con su disco EBS. Desplegar Compose y abrir la aplicación por un túnel SSH.

**CLI**
Inspeccionar con aws sts get-caller-identity y aws ec2 describe-instances.

**Terraform**
Representar VPC, SG, instancia, volumen y rol. Revisar terraform plan antes de aplicar.

**Evidencia y limpieza**
Prueba funcional, logs de app y costos. Eliminar recursos que ya no se utilicen.

**Decisión / idea clave:** No automatizar a ciegas: primero reconocer qué crea y cobra AWS.

**Notas para instructor**

Guías: [labs/00-monolito](../../../labs/00-monolito/) y [labs/01-ec2](../../../labs/01-ec2/). El acceso es por SSH restringido a la IP del participante y túnel; Session Manager solo se menciona. No pegar credenciales. Las guías están ensayadas en un emulador, no todavía en una cuenta real de AWS.

---
