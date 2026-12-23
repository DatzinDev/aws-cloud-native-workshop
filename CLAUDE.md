# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

# IT Tickets — contexto para continuar

## Objetivo

Curso intensivo de Datzin: **De Linux a cloud native con AWS**. El instructor es Alejandro Zárate. Es un taller virtual para amigos desarrolladores, ingenieros de datos e IA, con experiencia en despliegues en VMs Linux y herramientas open source, pero sin experiencia en cloud. Son cuatro sesiones de 2 horas (8 horas) y **el curso se repetirá**: no escribir fechas ni horarios en el material. Cada alumno usa su propia cuenta AWS, preparada antes de la primera sesión con [labs/00-preparacion](labs/00-preparacion/README.md); el presupuesto anunciado es de 10 USD. No convertir el curso en una certificación ni en un curso de desarrollo web.

El objetivo es que cada alumno termine con un sistema operativo en AWS y comprenda qué problema resuelve cada servicio, cómo configurarlo manualmente y cómo automatizarlo.

## Repositorio y estado actual

- Repo: `DatzinDev/aws-cloud-native-workshop`. Lee primero [README.md](README.md).
- Ya existe el monolito funcional de referencia: Python/FastAPI, SQLAlchemy, PostgreSQL, React/Vite, Dockerfile multietapa y Docker Compose. Frontend y API se sirven desde una imagen; adjuntos y base de datos usan volúmenes locales.
- `backend/app/main.py`: endpoints y lógica del sistema; `database.py`: modelos y DB; `auth.py`: JWT local, autenticación y usuarios demo. `backend/tests/test_api.py`: pruebas de API.
- `frontend/`: interfaz simple. `compose.yaml` y `.env.example` permiten ejecutar el monolito. Usar datos ficticios y cambiar credenciales fuera del entorno local.
- `labs/01-ec2/`, `labs/02-managed-services/` y `labs/03-cloud-native/` tienen guía, código y Terraform, probados en LocalStack pero **sin ensayar en AWS**. `labs/04-event-driven/` contiene objetivos y checkpoints, **no un laboratorio completo**.
- [Presentaciones y guiones](docs/presentaciones/README.md): cuatro decks PDF (38 diapositivas) y Markdown con notas del instructor, comandos, conceptos y fuentes oficiales. Los PDF son copias visuales; los Markdown son guiones editables. Los ejemplos de HCL son ilustrativos.
- No se ha verificado el despliegue real en AWS ni se han implementado las migraciones/plantillas Terraform; no marcar esas tareas como terminadas. Revisar estado del repo y ejecutar pruebas antes de tocar código.

## Comandos

```bash
# Sistema completo en http://localhost:8080
cp .env.example .env
docker compose up --build
docker compose down      # conserva los datos; con -v BORRA la base y los adjuntos

# Pruebas, desde backend/ (SQLite temporal, sin Docker)
python -m pip install -r requirements.txt -r requirements-dev.txt
python -m pytest
python -m pytest tests/test_api.py::TicketTests::test_ticket_lifecycle

# Desarrollo sin Docker: API desde backend/ (Compose no publica PostgreSQL, usar SQLite)
DATABASE_URL=sqlite:///dev.db JWT_SECRET=local-dev-secret-at-least-32-characters \
DEMO_USER_PASSWORD=student-demo-only DEMO_IT_PASSWORD=it-demo-only \
python -m uvicorn app.main:app --reload

# Frontend desde frontend/ (Vite redirige /api a localhost:8000)
npm ci
npm run dev
```

Usar `python -m pytest`, no `pytest`: así `backend/` queda en la ruta de importación. `npm run build` es la única comprobación del frontend; no hay linter.

## Detalles del código

- El mount de `static` en `main.py` debe quedar después de todas las rutas `/api`; solo existe dentro de la imagen.
- `storage.py` guarda los adjuntos en disco o en S3. Con S3, la descarga devuelve JSON con una URL firmada y `main.jsx` navega a ella.
- El motor de base de datos y el almacenamiento se resuelven al importar; las pruebas definen el entorno antes de importar `app`.
- No hay migraciones: `create_all` no modifica tablas existentes. Los usuarios demo ya creados tampoco cambian al editar las contraseñas del entorno.
- Todo endpoint de un ticket pasa por `accessible_ticket()`, que responde 404 (no 403) ante tickets ajenos para no revelar que existen.
- Las fechas se guardan en UTC sin zona (`now()`) y se devuelven con zona (`iso()`).
- El frontend no usa el plugin de React para Vite: cada `.jsx` debe importar `React`.
- Interfaz, errores de la API y material en español; código, identificadores y comentarios en inglés.

- `auth.py` elige el login al arrancar: con `COGNITO_ISSUER` valida access tokens de Cognito; sin él, usa el login local. `GET /api/config` se lo indica al frontend.

## Ensayo con LocalStack

Las sesiones 1 a 3 se ensayaron con LocalStack Pro, que necesita una licencia propia; el token nunca va en este repositorio. Para repetirlo:

- Trabajar en una copia de `labs/`, para no dejar estado de Terraform en el repositorio.
- Usar credenciales falsas, `AWS_ENDPOINT_URL`, `AWS_ENDPOINT_URL_S3` (`http://s3.localhost.localstack.cloud:4566`) y `AWS_CONFIG_FILE=/dev/null`, para no tocar la cuenta real.
- `ENFORCE_IAM=1` evalúa las políticas; probar la aplicación con un usuario que solo tenga la política del lab.
- En la sesión 3, ajustar la aplicación con `extra_environment` (`PGPORT=4510`, `PGSSLMODE=prefer`, endpoints, `COGNITO_ISSUER`, `COGNITO_DOMAIN`).

No emula: el arranque por `user_data`, TLS obligatorio en RDS, aislamiento de security groups, Service Quotas, las políticas administradas de CloudFront, subidas `multipart` por CloudFront, el estilo de managed login ni el correo en `userInfo`. **Eso solo se valida en AWS.**

## Alcance funcional

**User:** inicia sesión, crea sus tickets (asunto y descripción), comenta, sube/descarga adjuntos y consulta sus propios tickets. **IT:** inicia sesión, consulta todos los tickets, comenta, modifica prioridad/estado y resuelve. Estados actuales: `open`, `in_progress`, `resolved`. Cada ticket tiene fecha de vencimiento; en el monolito es 24 h desde creación. En la etapa final se notificará por correo de manera asíncrona y se programarán recordatorios de vencimiento. El objetivo no es desarrollar un producto complejo.

Conservar el flujo funcional y las restricciones de acceso en las cuatro etapas. No agregar roles, microservicios de negocio, funcionalidades de CRM ni dependencias innecesarias.

## Plan de sesiones

En cada sesión: 15 min conceptos y arquitectura, 65 min laboratorio guiado en AWS Console, 15 min AWS CLI, 20 min Terraform, 5 min checkpoint. Explicar primero la consola y qué recurso hace qué; CLI para operar e inspeccionar y Terraform al cierre para reproducibilidad. Adaptar los tiempos al ensayo; en sesión 3 el push de la imagen por CLI también es prerrequisito de ECS.

| Sesión | Servicios centrales | Resultado comprobable |
|---|---|---|
| 01 | IAM, VPC, EC2, Docker/Compose | Monolito en EC2 accesible mediante túnel/control de acceso; User crea ticket e IT lo resuelve. |
| 02 | RDS PostgreSQL, S3, Secrets Manager, IAM | DB y adjuntos fuera de EC2, privados y accesibles por la aplicación con su rol; sobreviven al reemplazo del compute. |
| 03 | ECR, ECS Fargate, ALB, CloudFront, Cognito | Imagen versionada, servicio saludable, acceso HTTPS, roles User/IT y mismo flujo sin depender de EC2. |
| 04 | SQS + DLQ, Lambda, SES, EventBridge Scheduler, CloudWatch; demo de CI/CD | Evento de correo y recordatorio observable, cancelación al resolver, logs/errores/reintentos. |

### Decisiones tomadas

- **Región:** `us-east-1`. **Repositorio:** público, para clonarlo en EC2 sin credenciales.
- **Orden de cada sesión:** consola, CLI y al final Terraform, que automatiza lo que se acaba de hacer a mano.
- **Sesión 1:** SSH desde la IP del alumno y túnel al puerto 8080. Session Manager solo se menciona.
- **Sesión 3:** ECS explícito (task definition, service, ALB) con la imagen monolítica detrás de CloudFront. Express Mode solo se menciona; el frontend no se separa.
- **Un solo código para las cuatro sesiones:** las variables de entorno activan cada servicio (`DB_SECRET_ARN`, `S3_BUCKET`, `COGNITO_*`, `QUEUE_URL`). Sin ellas, la aplicación se comporta como el monolito local.
- **Secretos:** la aplicación los lee con su rol, igual en EC2 que en ECS. El secreto lo gestiona el alumno, no RDS, para evitar la rotación automática.
- **Terraform:** una capa por sesión en `labs/NN-*/terraform/`, con estado local fuera de Git; cada capa lee los outputs de la anterior. Usa nombres y VPC distintos de los recursos manuales y sirve para recuperar una sesión perdida. Única excepción: la demo de `import` del bucket en la sesión 2.
- **En clase:** los alumnos aplican y destruyen la sesión 1. Las capas siguientes necesitan el estado de la anterior, así que las aplica el instructor antes de clase; en la sesión 2 los alumnos importan su bucket.

## Trabajo pendiente — continuar en este orden

1. **Ensayar etapa 01** en AWS, con autorización: seguir la guía como alumno, cronometrarla y corregir lo que no coincida con la consola.
2. **Ensayar etapa 02** en AWS, con autorización, a continuación de la etapa 01.
3. **Ensayar etapa 03** en AWS, con autorización. Atender sobre todo a los puntos que LocalStack no emula.
4. **Etapa 04**: publicar eventos en SQS desde API, Lambda worker de SES, DLQ, reintentos e idempotencia; definir contrato simple de mensaje. Programar un schedule por ticket y eliminarlo/cancelarlo al resolver; tratar carrera cerca del vencimiento y definir verificación de estado antes de recordatorios (o explicitar la limitación del demo). No usar datos reales ni destinatarios no verificados. Mostrar CloudWatch. CI/CD es una demo conceptual de GitHub Actions con OIDC, ECR e implementación de nueva revisión ECS, no requisito que todos implementen.
5. **IaC**: una plantilla o configuración legible por etapa, variables y outputs. Seguir la estrategia de capas y estado descrita arriba; no ejecutar apply sobre recursos manuales sin adopción explícita o un entorno de demo separado. Mantener estado, credenciales y secretos fuera de Git. Revisar `terraform fmt`, `validate` y `plan`; documentar costos y cleanup.
6. **Material docente**: conservar las cuatro presentaciones como guía. Preparar instrucciones paso a paso en cada `labs/NN-*/README.md`: prerequisitos, consola, comandos CLI, automatización Terraform, evidencia, troubleshooting y destrucción. Actualizar guiones/PDF si cambian decisiones. El examen lo hará Alejandro en Google Forms; no inventar criterios cuantitativos.
7. **Ensayo end-to-end y costos**: ejecutar las etapas en una cuenta de práctica autorizada, cronometrarlas y registrar resultados/limitaciones. Estimar costo por participante con región y tiempo de recursos activos, verificar precios/reglas actuales de AWS y dar pasos de limpieza completos. Budget alert no es hard cap; explicar recursos con cobro incluso sin tráfico, egreso/red, snapshots y servicios auxiliares. No prometer que Free Tier cubre todo.

## Reglas de implementación

- Mantener el proyecto sencillo, humano y navegable: código directo, nombres claros; no sobreingeniería, microservicios de negocio, Kubernetes ni abstracciones prematuras.
- El alumno debe poder seguir el curso acumulativamente y recuperar cada etapa con Terraform; mantener el monolito local ejecutable y no duplicar todo el código sin necesidad.
- Priorizar documentación oficial vigente de AWS/HashiCorp y verificar servicios/modos de despliegue, límites regionales y dependencias antes de cerrar instrucciones. Las fuentes de las diapositivas están en los guiones.
- Usar credenciales temporales/roles IAM, mínimo privilegio, RDS y S3 privados, no exponer secretos ni puertos de DB. No crear recursos facturables ni acceder a cuentas AWS sin autorización expresa. No aplicar Terraform destructivo sobre recursos ajenos.
- No cambiar stack, alcance, fechas o identidad visual sin razón y sin confirmación si cambia la experiencia del curso.
- Realizar cambios por etapas y commits pequeños, con comandos de prueba y evidencia real. No afirmar pruebas o despliegues que no se ejecutaron.

## Criterio de aceptación del taller

El participante debe poder iniciar sesión como User y levantar un ticket con adjunto, ingresar como IT y resolverlo, comprobar la persistencia y autorización en RDS/Cognito/S3, observar la entrega de correo y recordatorios de prueba, identificar los recursos, logs y costes, y limpiar el ambiente. Evaluación: examen en Google Forms (instructor) y aplicación ejecutada exitosamente.
