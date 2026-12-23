# 01 · Primer despliegue en AWS

**Objetivo:** ejecutar en una instancia EC2 el monolito que ya funciona en tu equipo.

```text
Tu navegador ── túnel SSH ──► EC2 (subnet pública)
                              └─ Docker Compose
                                 ├─ app: React + FastAPI
                                 └─ db: PostgreSQL
```

| Bloque | Tiempo |
|---|---|
| Conceptos | 15 min |
| [Consola](#consola) | 65 min |
| [AWS CLI](#aws-cli) | 15 min |
| [Terraform](#terraform) | 20 min |
| [Comprobación](#comprobación) | 5 min |

## Antes de empezar

- [00 · Preparación](../00-preparacion/) completo.
- Consola abierta con el usuario `taller` y la región **`us-east-1`**.
- El repositorio clonado en tu equipo.
- Una clave SSH para el taller:

```bash
ssh-keygen -t ed25519 -f ~/.ssh/it-tickets
```

La clave privada (`it-tickets`) nunca sale de tu equipo. A AWS solo se sube la pública (`it-tickets.pub`).

## Consola

### 1. Red (15 min)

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

Hoy usamos una subnet pública. Las privadas serán para RDS en la sesión 2, y las dos zonas, para RDS y el balanceador.

### 2. Security group (5 min)

**EC2 → Security Groups → Create security group**

| Campo | Valor |
|---|---|
| Name | `it-tickets-app` |
| Description | `IT Tickets server` |
| VPC | `it-tickets-vpc` |
| Inbound rule | SSH, origen **My IP** |
| Outbound rule | La predeterminada: todo permitido |

No abras 8080 ni 5432. La aplicación se usa por el túnel y PostgreSQL solo dentro de Docker.

### 3. Rol de la instancia (5 min)

**IAM → Roles → Create role → AWS service → EC2**. No agregues permisos y nómbralo `it-tickets-ec2`.

El rol es la identidad de la aplicación ante AWS. Hoy no puede hacer nada; en la sesión 2 le daremos acceso a S3 y Secrets Manager sin guardar claves en el servidor.

### 4. Instancia (15 min)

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

`t3.small` tiene 2 GB de memoria: la instancia compila el frontend y ejecuta PostgreSQL.

Espera a que el estado sea **Running** y copia la **Public IPv4 address**.

### 5. Aplicación (15 min)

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

Consulta las contraseñas de los usuarios de prueba. No compartas esta pantalla:

```bash
grep DEMO .env
```

### 6. Prueba (10 min)

En **otra terminal de tu equipo**, abre el túnel y déjalo activo:

```bash
ssh -i ~/.ssh/it-tickets -N -L 8080:localhost:8080 ec2-user@<IP_PUBLICA>
```

Abre <http://localhost:8080>. Tu navegador llega a EC2 por SSH, sin exponer la aplicación a internet.

1. Entra como `user@example.com`, crea un ticket y adjunta un archivo.
2. Sal y entra como `it@example.com`; responde, cambia la prioridad y resuélvelo.
3. Vuelve a entrar como User y revisa el resultado.

> **Session Manager** es otra forma de entrar: usa permisos de IAM en lugar de claves y no necesita el puerto 22. En el taller usamos SSH porque ya lo conoces.

## AWS CLI

Los mismos recursos, desde tu equipo:

```bash
aws sts get-caller-identity
aws configure list

aws ec2 describe-instances \
  --filters Name=tag:Name,Values=it-tickets \
  --query 'Reservations[].Instances[].{Id:InstanceId,Estado:State.Name,IP:PublicIpAddress,Tipo:InstanceType}' \
  --output table

aws ec2 describe-instance-status --instance-ids <INSTANCE_ID>

aws ec2 describe-security-groups \
  --filters Name=group-name,Values=it-tickets-app \
  --query 'SecurityGroups[].IpPermissions'
```

La última salida debe mostrar solo el puerto 22 con tu IP.

## Terraform

[`terraform/`](terraform/) describe lo que acabas de crear a mano. Usa otra VPC y el prefijo `it-tickets-tf`, así que **no toca tus recursos manuales**.

| Archivo | Equivale a |
|---|---|
| `network.tf` | Paso 1 |
| `ec2.tf` | Pasos 2 a 5 |
| `variables.tf` / `outputs.tf` | Lo que cambia / lo que necesitas después |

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

Al terminar, elimina este segundo entorno para no pagar dos instancias:

```bash
terraform destroy
```

`terraform.tfstate` relaciona el código con los recursos reales. No lo borres mientras existan ni lo subas a Git.

## Comprobación

- [ ] EC2 acepta SSH solo desde tu IP.
- [ ] La aplicación abre por el túnel.
- [ ] User crea un ticket con adjunto e IT lo resuelve.
- [ ] La CLI muestra tu cuenta y tu instancia.
- [ ] `terraform destroy` terminó sin errores.

## Al terminar la sesión

**Conserva** la VPC y la instancia `it-tickets`: la sesión 2 continúa desde aquí.

Si no vas a usarla hasta entonces, detenla con **Instance state → Stop**. Detenida no cobra cómputo, pero el disco sí. Al iniciarla de nuevo:

1. Copia la nueva IP pública; cambia en cada arranque.
2. Conéctate y ejecuta `cd app && docker compose up -d`. Los datos siguen en los volúmenes.

**No uses Terminate** ni `docker compose down -v`: ambos borran tus tickets.

### Si no vas a continuar el taller

Elimina en este orden: instancia (**Terminate**), security group, VPC, key pair y rol `it-tickets-ec2`. Comprueba en **EC2 → Volumes** que no quede ningún disco.

### Si perdiste esta sesión

Aplica el Terraform anterior y **no** ejecutes `destroy`: obtendrás el mismo resultado con el prefijo `it-tickets-tf`.

## Problemas frecuentes

| Síntoma | Causa y solución |
|---|---|
| SSH: `Connection timed out` | Tu IP cambió. En el security group, edita la regla SSH y elige **My IP** otra vez. Comprueba también que la subnet sea pública. |
| SSH: `Permission denied (publickey)` | Usa el usuario `ec2-user` y la clave `~/.ssh/it-tickets`. |
| La instancia no tiene IP pública | Faltó **Auto-assign public IP**. Termínala y créala de nuevo. |
| `permission denied` en `docker.sock` | Cierra la sesión SSH y vuelve a entrar. |
| `compose build requires buildx` | Ejecuta `instalar-docker.sh`: el Buildx que trae el sistema es antiguo. |
| Túnel: `Address already in use` | Usa otro puerto local: `-L 8081:localhost:8080` y abre <http://localhost:8081>. |
| La página no responde por el túnel | En la instancia: `docker compose ps` y `docker compose logs app`. |
| Terraform: `No valid credential sources` | Ejecuta `aws login` y repite el comando. |

**Referencias:** [VPC](https://docs.aws.amazon.com/vpc/latest/userguide/what-is-amazon-vpc.html) · [Security groups](https://docs.aws.amazon.com/vpc/latest/userguide/vpc-security-groups.html) · [Roles para EC2](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/iam-roles-for-amazon-ec2.html) · [Terraform AWS Provider](https://registry.terraform.io/providers/hashicorp/aws/latest/docs)
