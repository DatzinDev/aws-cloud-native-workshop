# 03 · Caché administrada

**Objetivo:** reemplazar el Redis de Compose por Amazon ElastiCache sin tocar el código.

![Transición 02 → 03](../../docs/presentaciones/ampliadas/arquitectura/06%20-%2002%20a%2003%20Transicion.png)

![Estado 03](../../docs/presentaciones/ampliadas/arquitectura/07%20-%2003%20Arquitectura%20-%20Cache%20administrada.png)

## La decisión

**Problema.** Redis comparte CPU, memoria y destino con la aplicación: si la instancia se reemplaza, la caché se va con ella. Y cuando haya dos servidores (etapa 06), cada uno tendría su propia caché, con respuestas distintas.

**Alternativas.** Quitar la caché, si las mediciones no muestran beneficio: es la opción más barata y a menudo la correcta. Mejorar consultas e índices. Dejar Redis en Compose mientras haya un solo servidor.

**Decisión.** ElastiCache con motor Redis OSS, un nodo pequeño en las subnets privadas. El patrón *cache-aside* no cambia y RDS sigue siendo la única fuente de verdad.

| Ganamos | Asumimos |
|---|---|
| Una caché compartida por todas las réplicas futuras. | Un nodo que cobra por hora, se use o no. |
| AWS opera el nodo: parches, reemplazo, métricas. | Latencia de red en cada lectura; TLS y security group que configurar. |
| El servidor de la aplicación queda más ligero. | TTL, invalidación y claves **siguen siendo nuestro código**. |

Dos modalidades: **nodos** (pagas por hora un tamaño fijo) y **serverless** (pagas por datos almacenados y uso, con un mínimo). Ninguna es siempre más barata; compara ambas en la [calculadora](https://calculator.aws/) con tu carga. ElastiCache también ofrece **Valkey**, compatible con Redis OSS y con precio menor: es una alternativa válida, pero un cambio de motor se decide, no se hace sin avisar.

## Antes de empezar

- [Etapa 02](../02-persistencia/) completa: la aplicación usa RDS y S3.
- Mide el punto de partida. En la instancia:

```bash
./labs/00-monolito/probar.sh
```

## Consola

### 1. Security group

**EC2 → Security Groups → Create security group**

| Campo | Valor |
|---|---|
| Name / Description | `it-tickets-cache` / `IT Tickets cache` |
| VPC | `it-tickets-vpc` |
| Inbound rule | Custom TCP 6379, origen: security group **`it-tickets-app`** |

Igual que con RDS: el origen es el security group de la aplicación, no una IP.

### 2. Subnet group

**ElastiCache → Subnet groups → Create subnet group**: nombre `it-tickets`, la VPC del taller y las dos subnets **privadas**.

### 3. Caché

**ElastiCache → Redis OSS caches → Create cache**. La consola propone primero Valkey y serverless; elige la configuración manual:

| Campo | Valor |
|---|---|
| Engine | **Redis OSS** |
| Deployment option | **Node-based cluster** (*Design your own cache → Cluster cache*) |
| Cluster mode | Disabled |
| Name | `it-tickets` |
| Node type | `cache.t4g.micro` |
| Number of replicas | 0 |
| Multi-AZ | Desactivado |
| Subnet group | `it-tickets` |
| Encryption in transit | **Activado** |
| Security group | Solo `it-tickets-cache` |
| Backups | Desactivados |

Sin réplicas ni backups: una caché no guarda nada que no se pueda reconstruir. Tarda varios minutos en estar **Available**. Copia su **Primary endpoint**, sin el puerto.

### 4. Cambiar la aplicación

En la instancia, detén el Redis local, quita `cache` de `COMPOSE_PROFILES` y agrega la dirección nueva en `.env`:

```bash
cd app
docker compose stop cache
nano .env
```

```bash
COMPOSE_PROFILES=queue,cron
REDIS_URL=rediss://<PRIMARY_ENDPOINT>:6379/0
```

`rediss://`, con dos eses, indica TLS.

```bash
docker compose up -d
```

No migramos claves: la caché nueva arranca vacía y se llena sola.

### 5. Prueba

```bash
./labs/00-monolito/probar.sh
```

Las líneas de caché deben mostrar `miss`, `hit` y de nuevo `miss` tras resolver el ticket, igual que antes.

Mira las claves que hay en ElastiCache:

```bash
docker compose exec app python -c "from app import cache; print(cache.client.keys('*'))"
```

Hay una entrada por ámbito: `tickets:it` y una `tickets:user:<id>` por usuario. Nunca se comparte una entrada entre usuarios.

Ahora simula una caída. En el security group `it-tickets-cache`, borra la regla de entrada y recarga la lista de tickets: tarda un segundo más y **funciona**, porque la aplicación lee de RDS cuando la caché no responde. Vuelve a crear la regla.

## AWS CLI

```bash
aws elasticache describe-replication-groups \
  --query 'ReplicationGroups[].{Id:ReplicationGroupId,Estado:Status,Endpoint:NodeGroups[0].PrimaryEndpoint.Address,TLS:TransitEncryptionEnabled}' \
  --output table

aws cloudwatch get-metric-statistics --namespace AWS/ElastiCache \
  --metric-name CacheHits --dimensions Name=CacheClusterId,Value=it-tickets-001 \
  --start-time "$(date -u -d '15 minutes ago' +%FT%TZ)" --end-time "$(date -u +%FT%TZ)" \
  --period 300 --statistics Sum
```

Repite la segunda consulta con `CacheMisses`. La proporción entre aciertos y fallos es la evidencia de si la caché sirve de algo; sin ella, no afirmes que mejora nada.

## Terraform

[`terraform/`](terraform/) crea el security group, el subnet group y el nodo sobre la red de la etapa 01:

```bash
cd labs/03-cache/terraform
terraform init
terraform apply
terraform output -raw env
```

Agrega esa línea al `.env` de la instancia y sigue el paso 4.

## Comprobación

- [ ] `probar.sh` pasa con el Redis local detenido.
- [ ] Las claves están en ElastiCache y hay una por ámbito.
- [ ] Sin acceso a la caché, la lista se sigue mostrando.
- [ ] El nodo no tiene acceso público: solo acepta el security group de la aplicación.

## Volver atrás

Agrega `cache` a `COMPOSE_PROFILES`, borra `REDIS_URL` del `.env` y ejecuta `docker compose up -d`. No hay datos que mover: los tickets están en RDS. También puedes dejar `REDIS_URL=` vacío para trabajar sin caché.

## Costo y limpieza

El nodo cobra por hora mientras existe y **no se puede detener**: solo eliminar y volver a crear. Como arranca vacío, eliminarlo entre prácticas no pierde nada. Consulta la [tabla de costos](../preparacion/README.md#cuánto-cuesta).

Para eliminarlo: la caché (sin backup final), el subnet group y el security group `it-tickets-cache`. Con Terraform, `terraform destroy` en esta carpeta.

## Problemas frecuentes

| Síntoma | Causa y solución |
|---|---|
| Siempre `miss` y un segundo de espera | La aplicación no llega a la caché. Revisa la regla 6379 del security group y que el nodo use `it-tickets-cache`. |
| Siempre `miss`, sin espera | `REDIS_URL` usa `redis://` contra un nodo con TLS. Usa `rediss://`. |
| No aparece la cabecera `X-App-Cache` | `REDIS_URL` está vacío: la aplicación trabaja sin caché. |
| `probar.sh`: se esperaba `miss` y llegó `hit` | Otra sesión leyó la lista a la vez. Repite la prueba. |

**Referencias:** [Qué es ElastiCache](https://docs.aws.amazon.com/AmazonElastiCache/latest/dg/WhatIs.html) · [Estrategias de caché](https://docs.aws.amazon.com/AmazonElastiCache/latest/dg/Strategies.html)

**Siguiente:** [04 · Notificaciones administradas](../04-notificaciones/).
