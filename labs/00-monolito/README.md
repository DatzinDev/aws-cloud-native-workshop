# 00 · Monolito completo en infraestructura propia

**Objetivo:** ejecutar en tu equipo el sistema completo y saber qué hace cada proceso antes de mover nada a AWS.

![Estado 00](../../docs/presentaciones/ampliadas/arquitectura/01%20-%2000%20Arquitectura%20-%20Monolito%20local.png)

Sin AWS todavía. Este es el punto de partida, no una arquitectura incorrecta: un servidor Linux con Docker Compose donde el equipo opera todo.

## Qué corre y por qué

| Servicio de Compose | Qué hace | Perfil |
|---|---|---|
| `web` | Nginx: sirve React compilado y envía `/api` a FastAPI | siempre |
| `app` | FastAPI: tickets, comentarios, adjuntos y login local | siempre |
| `db` | PostgreSQL | `db` |
| `cache` | Redis: guarda la lista de tickets unos segundos | `cache` |
| `queue` | RabbitMQ: la API deja ahí el aviso de "ticket creado" | `queue` |
| `worker` | Lee la cola y envía el correo | `queue` |
| `mail` | Mailpit: servidor SMTP de pruebas; captura los correos, no los envía | `queue` |
| `cron` | Cada minuto busca tickets vencidos sin resolver y encola un recordatorio | `cron` |

`COMPOSE_PROFILES` en `.env` es **la lista de lo que todavía operamos nosotros**. Cada etapa del curso quita una palabra de esa lista y la sustituye por un servicio de AWS.

> **¿Hace falta todo esto?** Para un CRUD pequeño bastan FastAPI y PostgreSQL. Redis se justifica con lecturas repetidas, y una cola, cuando guardar el ticket no debe depender del correo. Aquí existen desde el inicio para que la comparación con AWS sea justa.

## Práctica

### 1. Arrancar

```bash
cp .env.example .env
docker compose up --build -d
docker compose ps
```

Abre <http://localhost:8080> (aplicación) y <http://localhost:8025> (correos capturados).

| Rol | Correo | Contraseña inicial |
|---|---|---|
| User | `user@example.com` | `student-demo-only` |
| IT | `it@example.com` | `it-demo-only` |

Solo `web` y `mail` publican un puerto, y solo en `localhost`. Compruébalo en la columna de puertos de `docker compose ps`: PostgreSQL, Redis y RabbitMQ no salen del host.

### 2. Flujo funcional

```bash
./labs/00-monolito/probar.sh
```

[`probar.sh`](probar.sh) hace lo mismo que harías a mano: User crea un ticket con adjunto, IT lo ve y lo resuelve, y comprueba que User no puede cambiar el estado. **Volverás a ejecutarlo en cada etapa**: si pasa, la migración no rompió nada.

### 3. Caché: miss, hit e invalidación

Entra como IT y, con las herramientas del navegador abiertas, recarga la lista. La respuesta de `/api/tickets` trae la cabecera `X-App-Cache`:

- `miss`: se leyó de PostgreSQL y se guardó en Redis.
- `hit`: salió de Redis.

Cambia la prioridad de un ticket y recarga: vuelve a `miss`, porque la aplicación borra la entrada **después de guardar** en la base. Cada usuario tiene su propia entrada; IT tiene otra con todos los tickets.

Ahora detén Redis y recarga:

```bash
docker compose stop cache
docker compose logs app --tail 5
docker compose start cache
```

La lista sigue funcionando: una caché caída es una lectura lenta, no un error. La base de datos es la única fuente de verdad.

### 4. Cola: el ticket no espera al correo

```bash
docker compose stop worker
```

Crea un ticket. Se guarda sin problema, pero el correo no aparece en Mailpit. El mensaje espera en RabbitMQ:

```bash
docker compose exec queue rabbitmqctl list_queues name messages
docker compose start worker
```

El correo llega segundos después. En los logs del worker cada envío lleva su `event_id`:

```bash
docker compose logs worker --tail 5
```

### 5. Cron: recordatorios

Pon `TICKET_DUE_MINUTES=2` en `.env` y aplica el cambio con `docker compose up -d`. Crea dos tickets y resuelve uno. A los dos o tres minutos llega **un** correo "por vencer": el del ticket abierto.

```bash
docker compose logs cron --tail 5
```

### 6. Qué sobrevive a un reinicio

```bash
docker compose down
docker compose up -d
```

Tickets y adjuntos siguen ahí: viven en volúmenes. La caché arranca vacía, y es correcto.

> `docker compose down -v` **borra los volúmenes**: base de datos, adjuntos y cola. Úsalo solo cuando quieras empezar de cero.

## Comprobación

- [ ] `probar.sh` termina con `Todo correcto`.
- [ ] Viste `miss`, `hit` y otra vez `miss` después de un cambio.
- [ ] Con Redis detenido, la lista se sigue mostrando.
- [ ] Con el worker detenido, el ticket se guarda y el correo llega al reactivarlo.
- [ ] Llegó el recordatorio del ticket abierto y no el del resuelto.

## Para discutir

- Si este servidor se pierde, ¿qué se pierde con él? ¿Quién hace los backups y quién comprueba que se pueden restaurar?
- ¿Qué procesos comparten CPU, memoria y disco?
- ¿Qué pasaría con cron si hubiera dos copias de este servidor?

Lo que el código no garantiza, y conviene saber:

- El aviso se encola **después** de guardar el ticket. Si el proceso muere justo en medio, el ticket existe y el correo no sale. Evitarlo exige un *outbox* transaccional; aquí aceptamos esa ventana.
- El worker anota cada `event_id` enviado y descarta repetidos. Si muere entre enviar y anotar, el correo se repite al reintentar. No existe "exactamente una vez".
- Un mensaje mal formado se registra y se descarta. RabbitMQ puede apartarlos en otra cola; no lo configuramos, y en la etapa 04 SQS lo resuelve con una DLQ.
- No hay migraciones: el modelo ya incluye las columnas que usarán etapas posteriores, porque `create_all` crea tablas pero no modifica las existentes. Con datos reales y un esquema que cambia, usa una herramienta como Alembic y ejecuta cada migración una sola vez.

**Siguiente:** [01 · Rehost en EC2](../01-ec2/), el mismo Compose en una máquina de AWS.
