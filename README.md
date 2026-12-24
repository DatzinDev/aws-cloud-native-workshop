![De Linux a cloud native con AWS](docs/banner.svg)

# IT Tickets

Proyecto práctico del taller de Datzin. Un sistema sencillo de tickets de soporte que comienza como un monolito en Linux y evoluciona hacia servicios administrados en AWS.

**User** crea tickets, comenta y adjunta archivos. **IT** consulta todas las solicitudes, responde y gestiona su estado y prioridad.

## El recorrido

El sistema arranca completo en un servidor Linux y cada etapa reemplaza **una** responsabilidad por un servicio de AWS. La aplicación y sus reglas no cambian; cambia quién opera cada pieza.

| Etapa | Qué se retira | Qué entra | Resultado que se comprueba |
|---|---|---|---|
| [00 · Monolito](labs/00-monolito/) | — | Linux, Docker Compose, Nginx, PostgreSQL, Redis, RabbitMQ, worker, SMTP, cron | El flujo User/IT completo, con caché, correo y recordatorios |
| [01 · Rehost](labs/01-ec2/) | El servidor propio | EC2, EBS, VPC, IAM | El mismo Compose en una instancia, por túnel SSH |
| [02 · Persistencia](labs/02-persistencia/) | PostgreSQL y el volumen de adjuntos | RDS, S3, Secrets Manager | Los datos sobreviven a recrear los contenedores |
| [03 · Caché](labs/03-cache/) | Redis | ElastiCache | Misma caché, compartida y fuera del servidor |
| [04 · Notificaciones](labs/04-notificaciones/) | RabbitMQ, worker y SMTP | SQS + DLQ, Lambda, SES | El correo sale aunque el consumidor se pause; los fallos van a la DLQ |
| [05 · Recordatorios](labs/05-recordatorios/) | Cron | EventBridge Scheduler | Un horario por ticket; el resuelto no se recuerda |
| [06 · Escalamiento](labs/06-escalamiento/) | La instancia única | ALB, Auto Scaling group | Dos réplicas; perder una no pierde nada |
| [07 · Contenedores](labs/07-ecs-fargate/) | Las EC2 y Compose en producción | ECR, ECS, Fargate | Las mismas imágenes sin servidores que parchar |
| [08 · Frontend](labs/08-frontend/) | Nginx | S3, CloudFront | HTTPS; la interfaz se publica sin tocar el backend |
| [09 · Identidad](labs/09-cognito/) | El login propio | Cognito | Mismos roles y permisos, sin guardar contraseñas |
| [10 · Integraciones](labs/10-integracion/) | — | API Gateway, Lambda, SQS | Un sistema externo abre tickets, sin duplicados |

Cada guía sigue el mismo orden: **el problema, las alternativas, la decisión y lo que cuesta**; después la práctica en la consola, la CLI y Terraform; y al final cómo comprobarlo, cómo volver atrás y cómo limpiar. Ninguna etapa es obligatoria ni "la correcta": el objetivo es saber elegir. La [matriz de decisiones](docs/arquitectura/MATRIZ-DE-DECISIONES.md) lo resume.

Antes de la etapa 01, sigue la [preparación de la cuenta](labs/preparacion/), que incluye la tabla de costos.

**Material de clase:** [presentaciones y guiones](docs/presentaciones/) · [arquitectura](docs/arquitectura/). **Continuidad:** [contexto y pendientes](CLAUDE.md).

> **Estado.** La etapa 00 se ejecuta y se prueba en local. Las etapas 01 a 10 tienen guía y Terraform validado y ensayado en un emulador, **pero todavía no se han ensayado en una cuenta real de AWS**: los pasos de consola pueden diferir de lo que muestre AWS.

## Ejecutar el monolito

Requisitos locales: Docker con Compose.

```bash
cp .env.example .env
docker compose up --build -d
./labs/00-monolito/probar.sh
```

Abre [http://localhost:8080](http://localhost:8080). Los correos de prueba se ven en [http://localhost:8025](http://localhost:8025).

| Rol | Correo | Contraseña inicial |
|---|---|---|
| User | user@example.com | student-demo-only |
| IT | it@example.com | it-demo-only |

Las contraseñas provienen de `.env`. Son identidades de prueba: no uses datos reales ni expongas este ambiente a internet. Los puertos se publican solo en `localhost`.

`COMPOSE_PROFILES` en `.env` lista lo que este host ejecuta además de la aplicación (`db`, `cache`, `queue`, `cron`). La [etapa 00](labs/00-monolito/) explica cada servicio y cómo provocar sus fallos.

Para detenerlo, `docker compose down`; los volúmenes conservan los datos. `docker compose down -v` **elimina los datos**.

## Estructura

```text
backend/      API FastAPI, worker, recordatorios y pruebas
frontend/     React + Vite
nginx/        Configuración del proxy
labs/         Una carpeta por etapa: guía, scripts y Terraform
docs/         Presentaciones y arquitectura
compose.yaml  El sistema completo, con un perfil por servicio propio
Dockerfile    Dos imágenes: api (FastAPI) y web (Nginx con el frontend)
```

Un solo código para todas las etapas: las variables de entorno deciden si la aplicación usa el servicio local o el de AWS. La API se puede explorar en [/api/docs](http://localhost:8080/api/docs).

## Pruebas

Las pruebas de API usan una base SQLite temporal para no requerir Docker:

```bash
cd backend
python -m pip install -r requirements.txt -r requirements-dev.txt
python -m pytest
```

---

**Datzin** · Tecnología que construimos, aprendemos y compartimos.
