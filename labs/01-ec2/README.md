# 01 · Rehost en Amazon EC2

**Objetivo:** ejecutar en una instancia EC2 el mismo Compose que ya funciona en tu equipo, sin cambiar una línea de código.

![Transición 00 → 01](../../docs/presentaciones/ampliadas/arquitectura/02%20-%2000%20a%2001%20Transicion.png)

![Estado 01](../../docs/presentaciones/ampliadas/arquitectura/03%20-%2001%20Arquitectura%20-%20Rehost%20EC2.png)

## La decisión

**Problema.** Queremos el sistema en AWS con el menor cambio y el menor riesgo posibles.

**Alternativas.** Quedarse en el servidor propio, si el costo, la regulación o la latencia lo justifican. Ir directo a servicios administrados, si hay tiempo y la aplicación ya no guarda estado local.

**Decisión.** *Rehost*: una máquina virtual (EC2) con su disco (EBS) dentro de una red propia (VPC). Todo lo demás sigue en Compose.

| Ganamos | Seguimos asumiendo |
|---|---|
| Mismo código y mismas herramientas. | Parches del sistema, Docker, backups y capacidad. |
| Infraestructura que se crea y se destruye en minutos. | Una sola máquina: si falla, todo falla. |
| Primer contacto con cuenta, región, zona, VPC, IAM y security groups. | El disco vive en una zona y, por defecto, se borra con la instancia. |

Rehost no es cloud native: movimos el servidor de lugar, nada más.

## Antes de empezar

- [Preparación](../preparacion/) completa y [etapa 00](../00-monolito/) funcionando en tu equipo.
- Consola abierta con el usuario `taller` y la región **`us-east-1`**.
- Una clave SSH para el taller:

```bash
ssh-keygen -t ed25519 -f ~/.ssh/it-tickets
```

La clave privada (`it-tickets`) nunca sale de tu equipo. A AWS solo se sube la pública (`it-tickets.pub`).

## Consola

### 1. Red

**VPC → Your VPCs → Create VPC → VPC and more**

| Campo | Valor |
|---|---|
| Name tag auto-generation | `it-tickets` |
| IPv4 CIDR block | `10.0.0.0/16` |
| Availability Zones | 2 |
| Public subnets / Private subnets | 2 / 2 |
| NAT gateways | **None** (se cobra por hora) |
| VPC endpoints | None |
| DNS hostnames y DNS resolution | Activados |

Antes de crear, observa el diagrama. Después abre **Route tables** y compara: la tabla pública tiene una ruta `0.0.0.0/0` hacia la internet gateway y las privadas no. **Esa ruta es lo que hace pública a una subnet.**

Hoy usamos una subnet pública. Las privadas serán para la base de datos (etapa 02) y la caché (03); las dos zonas, para el balanceador (06).

### 2. Security group

**EC2 → Security Groups → Create security group**

| Campo | Valor |
|---|---|
| Name | `it-tickets-app` |
| Description | `IT Tickets server` |
| VPC | `it-tickets-vpc` |
| Inbound rule | SSH, origen **My IP** |
| Outbound rule | La predeterminada: todo permitido |

No abras 8080, 5432, 6379 ni 5672. La aplicación se usa por un túnel SSH, y PostgreSQL, Redis y RabbitMQ solo existen dentro de Docker.

### 3. Rol de la instancia

**IAM → Roles → Create role → AWS service → EC2**. No agregues permisos y nómbralo `it-tickets-ec2`.

El rol es la identidad de la aplicación ante AWS. Hoy no puede hacer nada; en la etapa 02 le daremos acceso a S3 y Secrets Manager sin guardar claves en el servidor.

> **IAM y security group no son lo mismo.** IAM decide qué llamadas a la API de AWS puede hacer una identidad. El security group decide qué conexiones de red entran y salen.

### 4. Instancia

Primero, **EC2 → Key Pairs → Actions → Import key pair**: nombre `it-tickets` y el contenido de `~/.ssh/it-tickets.pub`.

Después, **EC2 → Instances → Launch instances**:

| Campo | Valor |
|---|---|
| Name | `it-tickets` |
| AMI | Amazon Linux 2023, arquitectura **64-bit (x86)** |
| Instance type | `t3.small` |
| Key pair | `it-tickets` |
| VPC / Subnet | `it-tickets-vpc` / una subnet **public** |
| Auto-assign public IP | **Enable** |
| Security group | Existente: `it-tickets-app` |
| Storage | 16 GiB, gp3 |
| Advanced details → IAM instance profile | `it-tickets-ec2` |

`t3.small` tiene 2 GB de memoria para compilar el frontend y ejecutar los ocho contenedores. Si la compilación falla por memoria, usa `t3.medium`.

En **Storage → Advanced** verás **Delete on termination: Yes**. Ese disco guarda hoy la base de datos y los adjuntos: terminar la instancia los borra.

Espera a que el estado sea **Running** y copia la **Public IPv4 address**.

### 5. Aplicación

```bash
ssh -i ~/.ssh/it-tickets ec2-user@<IP_PUBLICA>
```

Dentro de la instancia:

```bash
sudo dnf install -y git
git clone https://github.com/DatzinDev/aws-cloud-native-workshop.git app
./app/labs/01-ec2/instalar-docker.sh
exit
```

Vuelve a entrar para que tu usuario pueda usar Docker:

```bash
ssh -i ~/.ssh/it-tickets ec2-user@<IP_PUBLICA>
cd app
./labs/01-ec2/crear-env.sh
docker compose up --build -d
docker compose ps
```

[`instalar-docker.sh`](instalar-docker.sh) instala Docker y agrega Compose, que Amazon Linux 2023 no incluye. [`crear-env.sh`](crear-env.sh) genera un `.env` con credenciales aleatorias.

Ejecuta la misma prueba que en tu equipo:

```bash
./labs/00-monolito/probar.sh
```

### 6. Prueba desde tu navegador

Consulta las contraseñas de los usuarios de prueba. No compartas esta pantalla:

```bash
grep DEMO .env
```

En **otra terminal de tu equipo**, abre el túnel y déjalo activo:

```bash
ssh -i ~/.ssh/it-tickets -N -L 8080:localhost:8080 -L 8025:localhost:8025 ec2-user@<IP_PUBLICA>
```

Abre <http://localhost:8080> (aplicación) y <http://localhost:8025> (correos capturados). Tu navegador llega a EC2 por SSH, sin exponer nada a internet.

1. Entra como `user@example.com`, crea un ticket y adjunta un archivo.
2. Sal y entra como `it@example.com`; responde, cambia la prioridad y resuélvelo.
3. Comprueba en Mailpit el correo del ticket.

> **Session Manager** es otra forma de entrar: usa permisos de IAM en lugar de claves y no necesita el puerto 22. Aquí usamos SSH porque ya lo conoces.

## AWS CLI

Los mismos recursos, desde tu equipo:

```bash
aws sts get-caller-identity
aws configure list

aws ec2 describe-instances \
  --filters Name=tag:Name,Values=it-tickets \
  --query 'Reservations[].Instances[].{Id:InstanceId,Estado:State.Name,IP:PublicIpAddress,Tipo:InstanceType,Zona:Placement.AvailabilityZone}' \
  --output table

aws ec2 describe-volumes \
  --filters Name=attachment.instance-id,Values=<INSTANCE_ID> \
  --query 'Volumes[].{Id:VolumeId,GiB:Size,Zona:AvailabilityZone,BorrarAlTerminar:Attachments[0].DeleteOnTermination}' \
  --output table

aws ec2 describe-security-groups \
  --filters Name=group-name,Values=it-tickets-app \
  --query 'SecurityGroups[].IpPermissions'
```

El disco está en la misma zona que la instancia y no puede conectarse a una de otra zona. La última salida debe mostrar solo el puerto 22 con tu IP.

En **EC2 → Instances → Monitoring** ya hay métricas de CPU y red: CloudWatch las recoge sin instalar nada. La memoria y el disco no aparecen; para eso haría falta un agente.

## Terraform

[`terraform/`](terraform/) describe lo que acabas de crear a mano. Usa otra VPC y el prefijo `it-tickets-tf`, así que **no toca tus recursos manuales**.

| Archivo | Equivale a |
|---|---|
| `network.tf` | Paso 1 |
| `ec2.tf` | Pasos 2 a 5 |
| `variables.tf` / `outputs.tf` | Lo que cambia / lo que necesitan las etapas siguientes |

```bash
cd labs/01-ec2/terraform
export TF_VAR_ssh_cidr="$(curl -s https://checkip.amazonaws.com)/32"

terraform init
terraform plan -out lab.tfplan
```

Lee el plan antes de aplicar: solo debe **crear** recursos.

```bash
terraform apply lab.tfplan
```

La instancia instala Docker y arranca la aplicación sola con `user_data`, lo que tarda unos minutos. Para seguir el proceso, usa el comando del output `ssh` y ejecuta `sudo tail -f /var/log/cloud-init-output.log`.

`terraform.tfstate` relaciona el código con los recursos reales. No lo borres mientras existan ni lo subas a Git.

Las etapas siguientes tienen su propia carpeta de Terraform y leen los outputs de esta. Si vas a seguir el curso **solo con Terraform**, conserva este entorno. Si lo aplicaste para compararlo con el manual, elimínalo para no pagar dos instancias:

```bash
terraform destroy
```

## Comprobación

- [ ] EC2 acepta SSH solo desde tu IP.
- [ ] `probar.sh` termina con `Todo correcto` dentro de la instancia.
- [ ] La aplicación y Mailpit abren por el túnel.
- [ ] La CLI muestra tu instancia y su disco, con la misma zona.

## Volver atrás

El servidor original sigue intacto: no migramos datos, desplegamos una copia. En un caso real, mantén el origen hasta validar el nuevo y evita que ambos reciban escrituras a la vez.

## Costo y limpieza

Mientras la instancia está encendida se cobran el cómputo, el disco y la IP pública. Consulta la [tabla de costos](../preparacion/README.md#cuánto-cuesta).

**Conserva** la VPC y la instancia `it-tickets`: la etapa 02 continúa desde aquí.

Para pausar, **Instance state → Stop**. Detenida no cobra cómputo, pero el disco sí. Al iniciarla de nuevo:

1. Copia la nueva IP pública; cambia en cada arranque.
2. Los contenedores vuelven solos. Si no, `cd app && docker compose up -d`.

**No uses Terminate** ni `docker compose down -v`: ambos borran tus tickets.

Si no vas a continuar, elimina en este orden: instancia (**Terminate**), security group, VPC, key pair y rol `it-tickets-ec2`. Comprueba en **EC2 → Volumes** que no quede ningún disco.

## Problemas frecuentes

| Síntoma | Causa y solución |
|---|---|
| SSH: `Connection timed out` | Tu IP cambió. En el security group, edita la regla SSH y elige **My IP** otra vez. Comprueba también que la subnet sea pública. |
| SSH: `Permission denied (publickey)` | Usa el usuario `ec2-user` y la clave `~/.ssh/it-tickets`. |
| La instancia no tiene IP pública | Faltó **Auto-assign public IP**. Termínala y créala de nuevo. |
| `permission denied` en `docker.sock` | Cierra la sesión SSH y vuelve a entrar. |
| `compose build requires buildx` | Ejecuta `instalar-docker.sh`: el Buildx que trae el sistema es antiguo. |
| La compilación termina con `Killed` | Falta memoria. Detén la instancia, cambia el tipo a `t3.medium` e iníciala. |
| Túnel: `Address already in use` | Usa otro puerto local: `-L 8081:localhost:8080` y abre <http://localhost:8081>. |
| La página no responde por el túnel | En la instancia: `docker compose ps` y `docker compose logs web app`. |
| Terraform: `No valid credential sources` | Ejecuta `aws login` y repite el comando. |

**Referencias:** [Estrategias de migración](https://docs.aws.amazon.com/prescriptive-guidance/latest/large-migration-guide/migration-strategies.html) · [VPC](https://docs.aws.amazon.com/vpc/latest/userguide/what-is-amazon-vpc.html) · [Security groups](https://docs.aws.amazon.com/vpc/latest/userguide/vpc-security-groups.html) · [Roles para EC2](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/iam-roles-for-amazon-ec2.html) · [Volúmenes EBS](https://docs.aws.amazon.com/ebs/latest/userguide/ebs-volumes.html)

**Siguiente:** [02 · Persistencia administrada](../02-persistencia/).
