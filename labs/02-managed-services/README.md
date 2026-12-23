# 02 · Servicios administrados

**Objetivo:** sacar los datos, los archivos y las credenciales del servidor, para poder reemplazarlo sin perder nada.

```text
Tu navegador ── túnel SSH ──► EC2: React + FastAPI ──► RDS PostgreSQL (subnet privada)
                                     │ rol IAM
                                     ├──► S3: adjuntos
                                     └──► Secrets Manager: credenciales de la base
```

| Bloque | Tiempo |
|---|---|
| Conceptos | 15 min |
| [Consola](#consola) | 65 min |
| [AWS CLI](#aws-cli) | 15 min |
| [Terraform](#terraform) | 20 min |
| [Comprobación](#comprobación) | 5 min |

## Antes de empezar

- La instancia `it-tickets` de la [sesión 1](../01-ec2/) está encendida, con al menos un ticket con adjunto.
- Si cambió tu IP, actualiza la regla SSH del security group `it-tickets-app`.
- Región **`us-east-1`**.

## Consola

RDS tarda varios minutos en crearse. **Lánzalo primero** y sigue con S3 mientras tanto.

### 1. RDS (15 min)

**Security group.** EC2 → Security Groups → Create security group:

| Campo | Valor |
|---|---|
| Name / Description | `it-tickets-db` / `IT Tickets database` |
| VPC | `it-tickets-vpc` |
| Inbound rule | PostgreSQL (5432), origen: security group **`it-tickets-app`** |

El origen es otro security group, no una IP: solo los servidores de la aplicación pueden conectarse.

**Subnet group.** RDS → Subnet groups → Create: nombre `it-tickets`, la VPC del taller, las dos zonas y las dos subnets **privadas**.

**Contraseña.** Genera una en tu equipo y guárdala en tu gestor de contraseñas; la usarás dos veces:

```bash
openssl rand -hex 16
```

**Base de datos.** RDS → Databases → Create database, con la opción que muestra toda la configuración (*Standard create* o *Full configuration*):

| Campo | Valor |
|---|---|
| Engine | PostgreSQL **17** |
| Template | Free tier, o Dev/Test si no aparece |
| Availability | Single-AZ |
| DB instance identifier | `it-tickets` |
| Master username | `tickets` |
| Credentials management | **Self managed**, con la contraseña anterior |
| Instance class | `db.t4g.micro` |
| Storage | 20 GiB gp3, sin autoscaling |
| VPC / Subnet group | `it-tickets-vpc` / `it-tickets` |
| Public access | **No** |
| Security group | Solo `it-tickets-db`; quita `default` |
| Additional configuration → **Initial database name** | `tickets` |
| Backup retention | 1 día |

No olvides *Initial database name*: sin él, la instancia se crea sin la base `tickets`.

### 2. S3 (5 min)

**S3 → Create bucket**: nombre único, por ejemplo `it-tickets-<tus-iniciales>-<número>`. Deja activado **Block all public access** y el resto por defecto.

### 3. Secrets Manager (5 min)

**Store a new secret → Other type of secret**, con dos pares clave/valor:

| Clave | Valor |
|---|---|
| `username` | `tickets` |
| `password` | La contraseña de RDS |

Nómbralo `it-tickets/db`, sin rotación automática. Copia su **ARN**; no es secreto.

### 4. Permisos del rol (10 min)

**IAM → Roles → `it-tickets-ec2` → Add permissions → Create inline policy → JSON**. Reemplaza `<BUCKET>` y `<SECRET_ARN>`:

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Effect": "Allow",
      "Action": ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"],
      "Resource": "arn:aws:s3:::<BUCKET>/attachments/*"
    },
    {
      "Effect": "Allow",
      "Action": "secretsmanager:GetSecretValue",
      "Resource": "<SECRET_ARN>"
    }
  ]
}
```

Nómbrala `it-tickets-data`. La aplicación solo puede usar una carpeta de un bucket y leer un secreto. La instancia obtiene credenciales temporales de este rol: no hay claves de AWS en el servidor.

### 5. Migración (20 min)

Espera a que RDS esté **Available** y copia su **Endpoint**. En la instancia:

```bash
cd app
git pull
nano .env
```

Agrega al final:

```bash
DB_HOST=<ENDPOINT_DE_RDS>
DB_SECRET_ARN=<SECRET_ARN>
S3_BUCKET=<BUCKET>
```

Copia los datos:

```bash
./labs/02-managed-services/migrar-datos.sh
```

[`migrar-datos.sh`](migrar-datos.sh) detiene la aplicación, copia la base con `pg_dump` y `pg_restore`, sube los adjuntos a S3 y compara los totales. **No modifica los datos originales.** Las filas `Local` y `RDS` deben coincidir.

Arranca la aplicación con los servicios nuevos y detén el PostgreSQL local:

```bash
docker compose -f compose.aws.yaml up --build -d
docker compose stop db
```

El aviso sobre *orphan containers* es normal: se refiere al PostgreSQL anterior. [`compose.aws.yaml`](../../compose.aws.yaml) usa la misma imagen; solo cambian las variables de entorno.

### 6. Prueba (10 min)

Abre el túnel de la sesión 1 y entra en <http://localhost:8080>:

1. El ticket de la sesión 1 sigue ahí y su adjunto se descarga.
2. Crea otro ticket con adjunto y búscalo en el bucket, dentro de `attachments/`.
3. Recrea el contenedor y comprueba que no se pierde nada:

```bash
docker compose -f compose.aws.yaml up -d --force-recreate
```

Al descargar, la API comprueba que puedes ver el ticket y devuelve una **URL firmada** que caduca en 60 segundos. El bucket sigue siendo privado.

## AWS CLI

Desde tu equipo:

```bash
aws rds describe-db-instances \
  --query 'DBInstances[].{Id:DBInstanceIdentifier,Estado:DBInstanceStatus,Endpoint:Endpoint.Address,Publica:PubliclyAccessible}' \
  --output table

echo "hola" > ejemplo.txt
aws s3 cp ejemplo.txt s3://<BUCKET>/demo/
aws s3 ls s3://<BUCKET> --recursive

aws secretsmanager describe-secret --secret-id it-tickets/db
```

`describe-secret` muestra los metadatos, no el valor. Evita `get-secret-value` mientras compartes pantalla.

Ahora repite la copia **desde la instancia**:

```bash
echo "hola" > ejemplo.txt
aws s3 cp ejemplo.txt s3://<BUCKET>/demo/
```

Falla con `AccessDenied`: tu usuario es administrador, pero el rol solo puede escribir en `attachments/`.

## Terraform

### Adoptar un recurso manual

Terraform puede empezar a administrar algo que ya existe. Hazlo con tu bucket:

```bash
cd labs/02-managed-services/importar-bucket
export TF_VAR_bucket_name=<BUCKET>
terraform init
terraform plan
```

El plan debe decir `1 to import`, `0 to add` y `0 to destroy`. Puede indicar un cambio en `force_destroy`, que es una opción de Terraform y no modifica el bucket. Si es así, ejecuta `terraform apply`.

[`main.tf`](importar-bucket/main.tf) incluye `prevent_destroy`: Terraform se negará a borrar el bucket.

### La sesión completa como código

[`terraform/`](terraform/) crea todo lo anterior sobre la red de la sesión 1. En clase la aplica el instructor, porque RDS tarda demasiado para este bloque. Fíjate en:

- `terraform_remote_state`: lee la VPC, el security group y el rol de la sesión 1.
- `password_wo` y `secret_string_wo`: la contraseña no se guarda en el estado ni en el plan.
- `aws_iam_policy.app`: los mismos permisos del paso 4.

## Comprobación

- [ ] La aplicación funciona con el PostgreSQL local detenido.
- [ ] Hay adjuntos en el bucket privado, bajo `attachments/`.
- [ ] Recrear el contenedor no pierde datos.
- [ ] La copia a `demo/` desde la instancia falla con `AccessDenied`.
- [ ] `terraform plan` importa el bucket sin crear ni destruir nada.

## Al terminar la sesión

**Conserva** RDS, el bucket, el secreto y la VPC para la sesión 3.

RDS cobra mientras está encendida y también por su almacenamiento. Si faltan días para la próxima sesión, usa **Actions → Stop temporarily**. AWS la vuelve a encender a los 7 días. Detén también la instancia EC2; al iniciarla, arranca la aplicación con:

```bash
cd app && docker compose -f compose.aws.yaml up -d
```

### Si no vas a continuar el taller

Elimina en este orden: RDS (sin snapshot final ni backups retenidos), subnet group, security group `it-tickets-db`, objetos y bucket, y secreto. Después sigue la limpieza de la [sesión 1](../01-ec2/#si-no-vas-a-continuar-el-taller).

### Si perdiste esta sesión

Necesitas la sesión 1 aplicada con Terraform:

```bash
cd labs/02-managed-services/terraform
terraform init
terraform apply
terraform output -raw env
```

Agrega esas líneas al `.env` de la instancia y ejecuta `docker compose -f compose.aws.yaml up --build -d`. Empezarás con una base vacía. Para eliminarlo, ejecuta `terraform destroy` aquí antes que en la sesión 1; **borra la base y los adjuntos**.

## Problemas frecuentes

| Síntoma | Causa y solución |
|---|---|
| `connection timed out` hacia RDS | La regla 5432 de `it-tickets-db` debe tener como origen `it-tickets-app`, y RDS debe usar ese grupo. |
| `database "tickets" does not exist` | Faltó *Initial database name*. Elimina la instancia de RDS y créala de nuevo. |
| `password authentication failed` | El secreto y RDS tienen contraseñas distintas. Cámbiala en RDS con **Modify** y repite. |
| `AccessDenied` al leer el secreto o subir un adjunto | Revisa el ARN, el nombre del bucket y `/attachments/*` en la política del rol. |
| `Unable to locate credentials` | La instancia no tiene el rol: **Actions → Security → Modify IAM role**. |
| `migrar-datos.sh`: `relation ... already exists` | RDS ya tiene tablas, por una migración anterior o porque la aplicación arrancó antes. No se cambió nada. Si los totales coinciden, continúa. |
| `Agrega DB_HOST a .env` | Falta esa variable en `.env`. |
| `terraform destroy`: `object with no attributes` | Destruiste antes la sesión 1. Ejecuta `terraform apply` en ella, después `destroy` en la 2 y al final en la 1. |
| La descarga muestra `Request has expired` | La URL firmada caducó. Descarga el archivo de nuevo desde el ticket. |

La conexión con RDS va cifrada (`PGSSLMODE=require`). En producción, comprueba también la identidad del servidor con `verify-full` y los [certificados de RDS](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/PostgreSQL.Concepts.General.SSL.html).

**Referencias:** [RDS en una VPC](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/USER_VPC.WorkingWithRDSInstanceinaVPC.html) · [URL firmadas](https://docs.aws.amazon.com/AmazonS3/latest/userguide/using-presigned-url.html) · [Secrets Manager](https://docs.aws.amazon.com/secretsmanager/latest/userguide/retrieving-secrets.html) · [Import en Terraform](https://developer.hashicorp.com/terraform/language/import)
