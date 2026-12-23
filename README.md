![De Linux a cloud native con AWS](docs/banner.svg)

# IT Tickets

Proyecto práctico del taller de Datzin. Un sistema sencillo de tickets de soporte que comienza como un monolito en Linux y evoluciona hacia servicios administrados en AWS.

**User** crea tickets, comenta y adjunta archivos. **IT** consulta todas las solicitudes, responde y gestiona su estado y prioridad.

## El taller

| Sesión | Arquitectura | Servicios |
|---|---|---|
| [00 · Preparación](labs/00-preparacion/) | Antes del curso | Cuenta, IAM, presupuesto, herramientas |
| [01 · Primer despliegue](labs/01-ec2/) | Monolito | IAM, VPC, EC2, Docker |
| [02 · Servicios administrados](labs/02-managed-services/) | Datos y archivos externos | RDS, S3, Secrets Manager |
| [03 · Cloud native](labs/03-cloud-native/) | Contenedores y autenticación | ECR, ECS Fargate, ALB, CloudFront, Cognito |
| [04 · Eventos y operación](labs/04-event-driven/) | Procesamiento asíncrono | SQS, Lambda, SES, EventBridge, CloudWatch |

**Material de clase:** [Presentaciones y guiones](docs/presentaciones/). **Continuidad:** [Contexto y pendientes](CLAUDE.md).

> Estado: monolito inicial implementado. Las migraciones y sus plantillas se incorporarán como laboratorios; todavía no han sido ejecutadas en AWS.

## Ejecutar el monolito

Requisitos locales: Docker con Compose.

```bash
cp .env.example .env
docker compose up --build
```

Abre [http://localhost:8080](http://localhost:8080).

| Rol | Correo | Contraseña inicial |
|---|---|---|
| User | user@example.com | student-demo-only |
| IT | it@example.com | it-demo-only |

Las contraseñas provienen de `.env`. Estas son identidades de prueba; no se deben utilizar datos reales ni exponer el ambiente de demostración a internet. Por defecto, el puerto se publica solo en localhost. Usa credenciales y una clave JWT distintas en cualquier despliegue accesible por terceros.

## Estructura

```text
backend/     API FastAPI, modelos, autenticación y pruebas
frontend/    React + Vite
labs/        Una etapa de migración por sesión
docs/        Material del curso
compose.yaml PostgreSQL + aplicación
Dockerfile   Construye frontend y backend en una imagen
```

La API se puede explorar en [/docs](http://localhost:8080/docs). El frontend y la API comparten el mismo proceso; PostgreSQL y los adjuntos se mantienen en volúmenes locales.

Para detener el laboratorio, ejecuta `docker compose down`. Los volúmenes conservan los datos. El comando `docker compose down -v` **elimina los datos** y permite reiniciar los usuarios de prueba.

## Pruebas

Las pruebas de API usan una base SQLite temporal para no requerir Docker:

```bash
cd backend
python -m pip install -r requirements.txt -r requirements-dev.txt
python -m pytest
```

---

**Datzin** · Tecnología que construimos, aprendemos y compartimos.
