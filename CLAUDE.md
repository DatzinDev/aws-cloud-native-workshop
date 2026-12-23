# IT Tickets — contexto para continuar

## Objetivo

Curso intensivo de Datzin: **De Linux a cloud native con AWS**. El instructor es Alejandro Zárate. Es un taller virtual para amigos desarrolladores, ingenieros de datos e IA, con experiencia en despliegues en VMs Linux y herramientas open source, pero sin experiencia en cloud. Se realizará del **4 al 7 de enero de 2027**, cuatro días consecutivos, **18:00–20:00, hora de Guadalajara** (8 horas). Requisito de los alumnos: una cuenta AWS preparada. No convertir el curso en una certificación ni en un curso de desarrollo web.

El objetivo es que cada alumno termine con un sistema operativo en AWS y comprenda qué problema resuelve cada servicio, cómo configurarlo manualmente y cómo automatizarlo.

## Repositorio y estado actual

- Repo: `zamax14/aws-cloud-native-workshop`, rama `master` al momento de este handoff. Lee primero [README.md](README.md).
- Ya existe el monolito funcional de referencia: Python/FastAPI, SQLAlchemy, PostgreSQL, React/Vite, Dockerfile multietapa y Docker Compose. Frontend y API se sirven desde una imagen; adjuntos y base de datos usan volúmenes locales.
- `backend/app/main.py`: endpoints y lógica del sistema; `database.py`: modelos y DB; `auth.py`: JWT local, autenticación y usuarios demo. `backend/tests/test_api.py`: pruebas de API.
- `frontend/`: interfaz simple. `compose.yaml` y `.env.example` permiten ejecutar el monolito. Usar datos ficticios y cambiar credenciales fuera del entorno local.
- `labs/01-ec2/` a `labs/04-event-driven/` contienen objetivos y checkpoints, **no laboratorios completos**.
- [Presentaciones y guiones](docs/presentaciones/README.md): cuatro decks PDF (38 diapositivas) y Markdown con notas del instructor, comandos, conceptos y fuentes oficiales. Los PDF son copias visuales; los Markdown son guiones editables. Los ejemplos de HCL son ilustrativos.
- No se ha verificado el despliegue real en AWS ni se han implementado las migraciones/plantillas Terraform; no marcar esas tareas como terminadas. Revisar estado del repo y ejecutar pruebas antes de tocar código.

## Alcance funcional

**User:** inicia sesión, crea sus tickets (asunto y descripción), comenta, sube/descarga adjuntos y consulta sus propios tickets. **IT:** inicia sesión, consulta todos los tickets, comenta, modifica prioridad/estado y resuelve. Estados actuales: `open`, `in_progress`, `resolved`. Cada ticket tiene fecha de vencimiento; en el monolito es 24 h desde creación. En la etapa final se notificará por correo de manera asíncrona y se programarán recordatorios de vencimiento. El objetivo no es desarrollar un producto complejo.

Conservar el flujo funcional y las restricciones de acceso en las cuatro etapas. No agregar roles, microservicios de negocio, funcionalidades de CRM ni dependencias innecesarias.

## Plan de sesiones

En cada sesión: 15 min conceptos y arquitectura, 65 min laboratorio guiado en AWS Console, 15 min AWS CLI, 20 min Terraform, 5 min checkpoint. Explicar primero la consola y qué recurso hace qué; CLI para operar e inspeccionar y Terraform al cierre para reproducibilidad. Adaptar los tiempos al ensayo; en sesión 3 el push de la imagen por CLI también es prerrequisito de ECS.

| Sesión | Servicios centrales | Resultado comprobable |
|---|---|---|
| 01 · 4 ene | IAM, VPC, EC2, Docker/Compose | Monolito en EC2 accesible mediante túnel/control de acceso; User crea ticket e IT lo resuelve. |
| 02 · 5 ene | RDS PostgreSQL, S3, Secrets Manager, IAM | DB y adjuntos fuera de EC2, privados y accesibles por la aplicación con su rol; sobreviven al reemplazo del compute. |
| 03 · 6 ene | ECR, ECS Fargate, ALB, CloudFront, Cognito | Imagen versionada, servicio saludable, acceso HTTPS, roles User/IT y mismo flujo sin depender de EC2. |
| 04 · 7 ene | SQS + DLQ, Lambda, SES, EventBridge Scheduler, CloudWatch; demo de CI/CD | Evento de correo y recordatorio observable, cancelación al resolver, logs/errores/reintentos. |

### Decisiones a reconciliar antes de implementar sesión 3

El README del laboratorio 03 propone **ECS Express Mode** y frontend independiente en S3 privado/CloudFront; la presentación explica ECS explícito (task definition, service, ALB) y muestra CloudFront → ALB → contenedor con React/FastAPI, aprovechando la imagen monolítica. **No asumir que se aprobaron ambos diseños.** Confirmar con Alejandro cuál será el camino principal. Recomendación técnica/didáctica: priorizar ECS explícito y la imagen existente si buscamos facilidad de enseñar manualmente y reducir cambios, presentar Express Mode como alternativa; si se conserva el frontend separado, documentar S3/OAC y behaviors de CloudFront para frontend/API y adaptar el diagrama. En ambos casos comprobar HTTPS, Cognito y el flujo de autorización.

En sesión 1 se mencionan túnel SSH y Session Manager como alternativa. Elegir un camino reproducible que no exponga la aplicación o PostgreSQL y explicar la diferencia; evitar que los alumnos tengan que aprender dos variantes a la vez.

## Trabajo pendiente — continuar en este orden

1. **Ensayar etapa 01**: ejecutar pruebas locales, construir Docker, documentar consola paso a paso con región, VPC de dos AZ (subnets públicas y privadas), rutas, SG, rol, EC2 Amazon Linux 2023 y conexión controlada. Completar comandos CLI, Terraform reproducible y checkpoint.
2. **Etapa 02**: crear RDS privado Single-AZ para práctica, bucket S3 privado, secreto y permisos mínimos. Adaptar el backend para almacenamiento S3 y lectura/inyección de secretos manteniendo una ruta local simple. Documentar migración o restauración de datos, probar adjuntos/roles y reinicio. Preparar script o comandos de demo.
3. **Etapa 03**: confirmar el diseño anterior antes de codificar. Preparar ECR, tareas Fargate y acceso mediante ALB/CloudFront. Integrar Cognito User Pool (grupos User/IT, app client adecuado, redirect/callback); validar issuer, expiración, firma, uso del token y audiencia/client_id según tipo, además de rol y propiedad de tickets en backend. Nunca confiar en el rol enviado por frontend. Documentar health check, task role vs execution role, red y conectividad al RDS/S3/secreto. Preparar código y configuración antes de clase.
4. **Etapa 04**: publicar eventos en SQS desde API, Lambda worker de SES, DLQ, reintentos e idempotencia; definir contrato simple de mensaje. Programar un schedule por ticket y eliminarlo/cancelarlo al resolver; tratar carrera cerca del vencimiento y definir verificación de estado antes de recordatorios (o explicitar la limitación del demo). No usar datos reales ni destinatarios no verificados. Mostrar CloudWatch. CI/CD es una demo conceptual de GitHub Actions con OIDC, ECR e implementación de nueva revisión ECS, no requisito que todos implementen.
5. **IaC**: una plantilla o configuración legible por etapa, variables y outputs. Elegir una estrategia clara de estado y reutilización/importación de recursos creados manualmente; no ejecutar apply sobre recursos manuales sin adopción explícita o un entorno de demo separado. Mantener estado, credenciales y secretos fuera de Git. Revisar `terraform fmt`, `validate` y `plan`; documentar costos y cleanup.
6. **Material docente**: conservar las cuatro presentaciones como guía. Preparar instrucciones paso a paso en cada `labs/NN-*/README.md`: prerequisitos, consola, comandos CLI, automatización Terraform, evidencia, troubleshooting y destrucción. Actualizar guiones/PDF si cambian decisiones. El examen lo hará Alejandro en Google Forms; no inventar criterios cuantitativos.
7. **Ensayo end-to-end y costos**: ejecutar las etapas en una cuenta de práctica autorizada, cronometrarlas y registrar resultados/limitaciones. Estimar costo por participante con región y tiempo de recursos activos, verificar precios/reglas actuales de AWS y dar pasos de limpieza completos. Budget alert no es hard cap; explicar recursos con cobro incluso sin tráfico, egreso/red, snapshots y servicios auxiliares. No prometer que Free Tier cubre todo.

## Reglas de implementación

- Mantener el proyecto sencillo, humano y navegable: código directo, nombres claros; no sobreingeniería, microservicios de negocio, Kubernetes ni abstracciones prematuras.
- El alumno debe poder seguir el curso acumulativamente. Propón y documenta cómo recuperar cada etapa (por ejemplo tags/commits o una configuración por etapa); mantener el monolito local ejecutable y no duplicar todo el código sin necesidad.
- Priorizar documentación oficial vigente de AWS/HashiCorp y verificar servicios/modos de despliegue, límites regionales y dependencias antes de cerrar instrucciones. Las fuentes de las diapositivas están en los guiones.
- Usar credenciales temporales/roles IAM, mínimo privilegio, RDS y S3 privados, no exponer secretos ni puertos de DB. No crear recursos facturables ni acceder a cuentas AWS sin autorización expresa. No aplicar Terraform destructivo sobre recursos ajenos.
- No cambiar stack, alcance, fechas o identidad visual sin razón y sin confirmación si cambia la experiencia del curso.
- Realizar cambios por etapas y commits pequeños, con comandos de prueba y evidencia real. No afirmar pruebas o despliegues que no se ejecutaron.

## Criterio de aceptación del taller

El participante debe poder iniciar sesión como User y levantar un ticket con adjunto, ingresar como IT y resolverlo, comprobar la persistencia y autorización en RDS/Cognito/S3, observar la entrega de correo y recordatorios de prueba, identificar los recursos, logs y costes, y limpiar el ambiente. Evaluación: examen en Google Forms (instructor) y aplicación ejecutada exitosamente.

**Primera tarea para Claude:** inspecciona el repositorio y los guiones, reporta inconsistencias relevantes, ejecuta las pruebas locales si el entorno lo permite y prepara un plan breve de implementación por etapa. Comienza con el laboratorio 01; no hagas cambios masivos ni despliegues sin autorización.
