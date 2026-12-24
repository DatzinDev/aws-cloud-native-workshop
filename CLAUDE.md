# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

# IT Tickets — contexto para continuar

## Objetivo

Curso de Datzin: **De Linux a cloud native con AWS**. El instructor es Alejandro Zárate. Es un taller para desarrolladores, ingenieros de datos e IA con experiencia en despliegues en Linux y herramientas open source, pero sin experiencia en cloud. Cada alumno usa su propia cuenta AWS, preparada con [labs/preparacion](labs/preparacion/README.md).

El sistema arranca completo en un servidor Linux y evoluciona en **once estados (00 a 10)**; cada uno reemplaza una responsabilidad por un servicio de AWS. El objetivo es que el alumno entienda qué problema resuelve cada servicio, **por qué podría no usarlo**, cómo configurarlo a mano y cómo automatizarlo. El estado 10 no es "mejor" que el 00: el objetivo es saber elegir. No convertir el curso en una certificación ni en un curso de desarrollo web.

**El orden 00→10 está congelado. El número de sesiones, los minutos y el presupuesto no:** se decidirán después de impartir el curso una vez y medirlo. No escribir fechas, horarios, duraciones ni un costo total prometido en el material. Puede haber etapas que solo demuestre el instructor.

## Repositorio y estado actual

- Repo: `DatzinDev/aws-cloud-native-workshop`. Lee primero [README.md](README.md).
- `backend/app/`: `main.py` (endpoints), `tickets.py` (reglas compartidas para crear tickets), `database.py` (modelos), `auth.py` (login local o Cognito), `storage.py` (disco o S3), `cache.py` (cache-aside con Redis), `notifications.py` (publica en RabbitMQ o SQS; programa en Scheduler), `worker.py` (envía los correos), `reminders.py` (comando que ejecuta cron).
- `frontend/`: interfaz React. `nginx/`: proxy que sirve el frontend compilado y reenvía `/api`.
- `compose.yaml`: el sistema completo, con un perfil por servicio propio. `Dockerfile`: dos targets, `api` y `web`.
- `labs/NN-*/`: una carpeta por etapa con guía, scripts y `terraform/`. `labs/preparacion/`: cuenta, herramientas y tabla de costos.
- `docs/arquitectura/`: matriz de decisiones, fuentes y diagramas Mermaid. `docs/presentaciones/ampliadas/`: 70 diapositivas en seis bloques, con las 21 láminas V3 (`arquitectura/`); las produce otro flujo, aquí solo se corrigen los Markdown cuando contradicen los labs.
- **Probado en local:** pytest, build del frontend y el Compose completo de la etapa 00 con `labs/00-monolito/probar.sh`.
- **Ensayado en emulador (LocalStack):** las diez capas de Terraform aplican en orden, y los flujos de Lambda de las etapas 04, 05 y 10 funcionan contra la base emulada.
- **No verificado en AWS real:** ninguna etapa. Alejandro ensaya el curso como alumno en su cuenta; no marcar esa tarea como terminada ni ejecutar nada contra AWS sin autorización. Los pasos de consola de las guías se escribieron sin ver la consola y pueden diferir.

## Comandos

```bash
# Sistema completo: http://localhost:8080 (aplicación) y http://localhost:8025 (correos de prueba)
cp .env.example .env
docker compose up --build -d
./labs/00-monolito/probar.sh   # flujo User/IT contra la API; admite una URL como argumento
docker compose down            # conserva los datos; con -v BORRA la base, los adjuntos y la cola

# Pruebas, desde backend/ (SQLite temporal, sin Docker)
python -m pip install -r requirements.txt -r requirements-dev.txt
python -m pytest
python -m pytest tests/test_api.py::TicketTests::test_ticket_lifecycle

# Desarrollo sin Docker: API desde backend/ (sin caché ni cola; usar SQLite)
DATABASE_URL=sqlite:///dev.db JWT_SECRET=local-dev-secret-at-least-32-characters \
DEMO_USER_PASSWORD=student-demo-only DEMO_IT_PASSWORD=it-demo-only \
python -m uvicorn app.main:app --reload

# Frontend desde frontend/ (Vite redirige /api a localhost:8000)
npm ci
npm run dev

# Paquete de una función Lambda (usa Docker): carpeta de salida y handler
./labs/04-notificaciones/lambda/build.sh labs/04-notificaciones/lambda/build labs/04-notificaciones/lambda/handler.py
```

Usar `python -m pytest`, no `pytest`: así `backend/` queda en la ruta de importación. `npm run build` es la única comprobación del frontend; no hay linter.

## Un solo código, once estados

Las variables de entorno deciden qué usa la aplicación. **Cada variable activa una sola pieza**; no activar un servicio por una variable colateral.

| Etapa | En `.env` / task definition | Efecto |
|---|---|---|
| 00–01 | `COMPOSE_PROFILES=db,cache,queue,cron` | Todo local |
| 02 | quita `db`; `DB_HOST`, `DB_SECRET_ARN`, `PGSSLMODE`, `S3_BUCKET` | RDS, Secrets Manager y S3 |
| 03 | quita `cache`; `REDIS_URL=rediss://…` | ElastiCache |
| 04 | quita `queue`; `QUEUE_URL`, `QUEUE_ARN`, `NOTIFY_EMAIL` | SQS en lugar de RabbitMQ (`QUEUE_URL` gana) |
| 05 | quita `cron`; `SCHEDULE_GROUP`, `SCHEDULER_ROLE_ARN` | Un horario por ticket |
| 06 | el `.env` completo vive en un secreto | Réplicas idénticas, mismo `JWT_SECRET` |
| 07 | las mismas variables en la task definition | ECS |
| 08 | — (la tarea pierde el contenedor `web`) | S3 + CloudFront |
| 09 | `COGNITO_ISSUER`, `COGNITO_CLIENT_ID`, `COGNITO_DOMAIN` | Cognito; desactiva el login local |
| 10 | — (dos funciones Lambda nuevas) | Entrada de sistemas externos |

## Detalles del código

- Todas las rutas del backend viven bajo `/api` (también `/api/docs`): así una sola regla de proxy las alcanza. FastAPI ya no sirve el frontend.
- El motor de base de datos, la caché, el almacenamiento y los clientes de AWS se resuelven al importar; las pruebas definen el entorno antes de importar `app`.
- **No hay migraciones.** El modelo incluye desde el inicio las columnas de etapas posteriores (`cognito_sub`, `reminded_at`, `source`, `external_id`, tabla `sent_events`), porque `create_all` no modifica tablas existentes. Cambiar una tabla ya desplegada exige introducir una herramienta de migraciones.
- Todo endpoint de un ticket pasa por `accessible_ticket()`, que responde 404 (no 403) ante tickets ajenos para no revelar que existen.
- Las fechas se guardan en UTC sin zona (`now()`) y se devuelven con zona (`iso()`).
- Caché: una entrada por ámbito (`tickets:it`, `tickets:user:<id>`), TTL corto, invalidación después del commit y lectura de la base si Redis falla. `GET /api/tickets` informa `X-App-Cache: hit|miss`.
- Eventos: se publican **después** del commit y un fallo solo se registra. Contrato `{type, event_id, ticket_id, recipient}`; `event_id` es determinista (`ticket_due:7`). No se promete exactamente-una-vez: las guías explican la ventana y cuándo haría falta un *outbox*.
- `worker.handle()` es la lógica compartida por el worker local (RabbitMQ + SMTP) y la Lambda (`labs/04-notificaciones/lambda/handler.py`, SQS + SES). Con base de datos descarta duplicados (`sent_events`) y recordatorios de tickets resueltos; sin ella (Lambda en la etapa 04) no puede.
- `tickets.create_ticket()` la usan la API y, en la etapa 10, `create_from_alert()`: la restricción única `source + external_id` hace idempotente una alerta repetida. Los tickets de alertas pertenecen a `monitoreo@example.com`, rol User sin contraseña; no hay tercer rol.
- `auth.py` elige el login al arrancar: con `COGNITO_ISSUER` valida access tokens de Cognito; sin él, usa el login local. `GET /api/config` se lo indica al frontend.
- El frontend no usa el plugin de React para Vite: cada `.jsx` debe importar `React`.
- Interfaz, errores de la API y material en español; código, identificadores y comentarios en inglés.

## Terraform

- Una capa por etapa en `labs/NN-*/terraform/`, con estado local fuera de Git. Cada capa lee los outputs de las anteriores con `terraform_remote_state` y usa el prefijo `it-tickets-tf` y una VPC propia: **no toca los recursos creados a mano**. Única excepción: la demo de `import` del bucket en la etapa 02.
- Cuando una etapa cambia un recurso de una capa anterior, esa etapa entrega un archivo de variables y **se vuelve a aplicar la capa anterior**: la 05 conecta la Lambda de la 04 a la VPC (`stage04_tfvars`); la 08 quita Nginx de la tarea de la 07 (`serve_frontend = false`); la 09 le agrega Cognito (`stage07_tfvars`).
- La 07 hace el corte con una regla del listener del balanceador de la 06; borrarla es la vuelta atrás.
- Secretos con valores efímeros y `_wo`: no quedan en el estado ni en el plan.
- Las funciones Lambda en la VPC (05 y 10) salen por un NAT gateway creado en la 05. Instancias y tareas usan subnets públicas con IP propia y security groups cerrados.

## Ensayo con LocalStack

Necesita LocalStack Pro con licencia propia; el token nunca va en este repositorio. Para repetirlo:

- Trabajar en una copia de `labs/` y `backend/`, para no dejar estado de Terraform en el repositorio.
- Usar credenciales falsas, `AWS_ENDPOINT_URL`, `AWS_ENDPOINT_URL_S3` (`http://s3.localhost.localstack.cloud:4566`) y `AWS_CONFIG_FILE=/dev/null`, para no tocar la cuenta real.
- `ENFORCE_IAM=1` evalúa las políticas.
- En la copia de la capa 04: verificar el correo con `aws ses verify-email-identity` y quitar `aws_sesv2_email_identity` y la condición `ses:FromAddress`.
- En la copia de la capa 08: sustituir los `data` de políticas administradas de CloudFront por sus identificadores publicados.
- La capa 09 falla al crear `aws_cognito_managed_login_branding`; el resto se crea.
- Para que las Lambda lleguen a la base emulada: `PGPORT=4510`, `PGSSLMODE=prefer` y, sin TLS en la caché, `REDIS_URL` vacío.

No emula: el arranque por `user_data` (ni por tanto el Auto Scaling group real), TLS obligatorio en RDS y ElastiCache, aislamiento de security groups y rutas (NAT), Service Quotas, las políticas administradas de CloudFront, subidas `multipart` por CloudFront, el estilo de managed login, el correo en `userInfo`, las etiquetas de SES v2 ni la condición `ses:FromAddress`. **Eso solo se valida en AWS.**

## Alcance funcional

**User:** inicia sesión, crea sus tickets (asunto y descripción), comenta, sube/descarga adjuntos y consulta sus propios tickets. **IT:** inicia sesión, consulta todos los tickets, comenta, modifica prioridad/estado y resuelve. Estados: `open`, `in_progress`, `resolved`. Cada ticket vence a los `TICKET_DUE_MINUTES` de crearse; al crearlo se envía un correo y, si vence sin resolverse, un recordatorio.

Conservar el flujo funcional y las restricciones de acceso en los once estados. No agregar roles, microservicios de negocio, funcionalidades de CRM ni dependencias innecesarias.

## Trabajo pendiente — continuar en este orden

1. **Ensayo en AWS real**, etapa por etapa y en orden, siguiendo cada guía como alumno: lo hace Alejandro. Corregir lo que no coincida con la consola. Puntos a vigilar: memoria de `t3.small` con ocho contenedores y la compilación; TLS de ElastiCache con `rediss://`; tiempo de arranque de las instancias del Auto Scaling group frente al *grace period*; salida de las Lambda por el NAT gateway; `ses:FromAddress`; managed login de Cognito; subida de adjuntos por CloudFront.
2. **Medir tiempos y costos** del ensayo y, con eso, agrupar las etapas en sesiones. Contrastar la tabla de `labs/preparacion` con la factura.
3. **Reexportar PDF y PPTX** de `docs/presentaciones/ampliadas/`: los Markdown de las diapositivas 8, 13, 26, 38, 50 y 60 se ajustaron a los labs.
4. **Material anterior de cuatro sesiones** (`docs/presentaciones/0N-*.md` y PDF) y `compose.aws.yaml`: quedaron obsoletos; decidir si se retiran.
5. El examen lo hará Alejandro en Google Forms; no inventar criterios cuantitativos.

## Reglas de implementación

- Mantener el proyecto sencillo, humano y navegable: código directo, nombres claros; no sobreingeniería, microservicios de negocio, Kubernetes, brokers adicionales ni abstracciones prematuras.
- Cada etapa cambia **una** cosa observable. No agrupar cambios de forma que el alumno no vea el antes y el después. Compose local debe seguir funcionando completo y sin credenciales de AWS.
- Cada guía explica: problema → alternativas (incluida quedarse como está) → decisión y lo que cuesta → consola → CLI → Terraform → comprobación → vuelta atrás → costo y limpieza.
- Priorizar documentación oficial vigente de AWS/HashiCorp y verificar servicios, límites regionales y precios antes de cerrar instrucciones. Fuentes en `docs/arquitectura/FUENTES.md`.
- Usar credenciales temporales/roles IAM, mínimo privilegio, RDS y S3 privados, no exponer secretos ni puertos internos. No crear recursos facturables ni acceder a cuentas AWS sin autorización expresa. No aplicar Terraform destructivo sobre recursos ajenos.
- No cambiar stack, alcance, orden de etapas o identidad visual sin razón y sin confirmación.
- Realizar cambios por etapas y commits pequeños, con evidencia real. No afirmar pruebas o despliegues que no se ejecutaron; distinguir siempre local, emulador y AWS real.

## Criterio de aceptación del taller

Una persona que sabe desplegar en Linux puede seguir la evolución, entender por qué se tomó **y por qué podría rechazarse** cada decisión, y comprobar la aplicación en cada estado: User levanta un ticket con adjunto, IT lo resuelve, llegan el correo y el recordatorio, la autorización se mantiene y un sistema externo abre tickets sin duplicarlos. Al terminar distingue EC2, ECS, Fargate y Lambda; servicios dentro y fuera de su VPC; IAM, autenticación y autorización de negocio; contenedor y orquestación; y sabe por qué hacen falta reintentos e idempotencia. Identifica recursos, logs y costos, y limpia el ambiente. Evaluación: examen en Google Forms (instructor) y aplicación ejecutada con éxito.
