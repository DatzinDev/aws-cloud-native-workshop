# Preparación de la cuenta

**Objetivo:** tener la cuenta de AWS y las herramientas listas antes de la [etapa 01](../01-ec2/). La [etapa 00](../00-monolito/) no necesita AWS.

Hazlo **al menos una semana antes**. AWS puede pedir que se verifique una cuenta nueva antes de permitir CloudFront, y la respuesta de soporte puede tardar varios días.

## 1. Cuenta de AWS

1. Crea la cuenta en [aws.amazon.com](https://aws.amazon.com/) o usa una personal. No uses la cuenta de tu empresa.
2. Entra como root y activa MFA: menú de tu cuenta → **Security credentials** → **Assign MFA device**.
3. Selecciona la región **US East (N. Virginia) `us-east-1`** en la barra superior. Todo el taller usa esa región.

Las cuentas nuevas pueden estar en el plan gratuito, que [no incluye todos los servicios](https://docs.aws.amazon.com/awsaccountbilling/latest/aboutv2/free-tier-plans.html). Si la comprobación del paso 5 indica que un servicio no está disponible en tu plan, tendrás que pasar al plan de pago para completar el taller. En ese plan, el uso que no cubran tus créditos se cobra.

## 2. Usuario de trabajo

Root solo se usa para administrar la cuenta. Para el taller:

1. **IAM → Users → Create user**, con nombre `taller` y acceso a la consola.
2. **Attach policies directly → AdministratorAccess**. Es un permiso amplio, aceptable solo en una cuenta de práctica.
3. Activa MFA para este usuario.
4. Cierra la sesión de root y entra como `taller`.

No crees access keys: la CLI usará credenciales temporales.

## 3. Alerta de presupuesto

**Billing and Cost Management → Budgets → Create budget → Monthly cost budget**: el monto que no quieras superar y tu correo.

> La alerta avisa; **no detiene el gasto**. Al terminar cada práctica, sigue su sección de limpieza.

### Cuánto cuesta

Depende de **cuántas horas dejes encendido cada recurso**, no de cuánto uses la aplicación. No hay un total garantizado: calcula el tuyo con esta tabla y tu calendario.

Precios bajo demanda de `us-east-1`, sin impuestos, créditos ni capa gratuita. Son una referencia; **compruébalos** en la [calculadora de AWS](https://calculator.aws/) antes de cada edición del curso.

| Recurso | Desde la etapa | USD por hora | ¿Se puede pausar? |
|---|---|---:|---|
| EC2 `t3.small` con IP pública y disco de 16 GB | 01 | 0.028 | Sí (Stop); el disco sigue cobrando |
| RDS `db.t4g.micro` con 20 GB | 02 | 0.019 | Sí, hasta 7 días; el almacenamiento sigue cobrando |
| ElastiCache `cache.t4g.micro` | 03 | 0.016 | No: eliminar y volver a crear |
| NAT gateway con su IP pública | 05 | 0.050, más 0.045 por GB | No: eliminar y volver a crear |
| ALB con sus dos IP públicas | 06 | 0.033, más un poco según el tráfico | No: eliminar y volver a crear |
| Segunda y tercera instancia del Auto Scaling group | 06 | 0.028 cada una | Sí: capacidad deseada en 0 |
| Tarea de Fargate (0.25 vCPU, 0.5 GB) con IP pública | 07 | 0.017 cada una | Sí: tareas deseadas en 0 |

Lo que cobra **por uso** y en estas prácticas suma centavos o nada: S3, SQS, Lambda, SES, EventBridge Scheduler, CloudFront, Cognito, API Gateway y ECR. Cada secreto de Secrets Manager y cada alarma de CloudWatch tienen un cargo mensual pequeño.

Con todo encendido, el gasto por hora va subiendo con las etapas:

| Tienes encendido | USD por hora | USD por día |
|---|---:|---:|
| Etapa 01 | 0.03 | 0.7 |
| Hasta la 03 (EC2, RDS, caché) | 0.06 | 1.5 |
| Hasta la 05 (más NAT gateway) | 0.11 | 2.7 |
| Etapa 06 (más ALB y dos instancias) | 0.20 | 4.8 |
| Etapas 07 a 10 (dos tareas en lugar de instancias) | 0.18 | 4.3 |

Dos conclusiones prácticas:

- **Olvidar la limpieza al final cuesta más de 4 USD al día.**
- Si entre una práctica y la siguiente pasan días, pausa lo que se puede pausar y elimina lo que no (caché, NAT gateway, balanceador): volver a crearlos lleva minutos.

Una cuenta nueva puede tener créditos o capa gratuita que cubran parte; no cuentes con que lo cubran todo. Precios vigentes: [EC2](https://aws.amazon.com/ec2/pricing/on-demand/) · [RDS](https://aws.amazon.com/rds/postgresql/pricing/) · [ElastiCache](https://aws.amazon.com/elasticache/pricing/) · [NAT gateway](https://aws.amazon.com/vpc/pricing/) · [ELB](https://aws.amazon.com/elasticloadbalancing/pricing/) · [Fargate](https://aws.amazon.com/fargate/pricing/).

## 4. Herramientas

| Herramienta | Comprobar | Instalación |
|---|---|---|
| Git y cliente SSH | `git --version` · `ssh -V` | Paquetes de tu sistema |
| Docker con Compose y Buildx | `docker compose version` · `docker buildx version` | [Docker](https://docs.docker.com/get-started/get-docker/) |
| AWS CLI 2.32 o posterior | `aws --version` | [AWS CLI](https://docs.aws.amazon.com/cli/latest/userguide/getting-started-install.html) |
| Terraform 1.11 o posterior | `terraform version` | [Terraform](https://developer.hashicorp.com/terraform/install) |
| Node.js 22 o posterior (etapa 08) | `node --version` | [Node.js](https://nodejs.org/) |
| curl 7.75 o posterior (etapa 10) | `curl --version` | Paquetes de tu sistema |

En Windows, usa WSL 2 para ejecutar los mismos comandos.

Conecta la CLI con tu usuario `taller`:

```bash
aws configure set region us-east-1
aws login
aws sts get-caller-identity
```

El ARN debe terminar en `user/taller`.

## 5. Comprobar la cuenta

[`comprobar-cuenta.sh`](comprobar-cuenta.sh) crea un load balancer, un clúster de ECS vacío y una distribución de CloudFront deshabilitada, y los elimina al terminar. El load balancer se cobra por hora, por lo que el costo debería ser de centavos o menos.

```bash
git clone https://github.com/DatzinDev/aws-cloud-native-workshop.git
cd aws-cloud-native-workshop
./labs/preparacion/comprobar-cuenta.sh
```

Si aún no instalas la CLI, puedes ejecutar los mismos comandos en **CloudShell**, el icono de terminal de la consola de AWS.

| Resultado | Qué hacer |
|---|---|
| `CloudFront`: *account must be verified* | Abre un caso en **Support Center → Account and billing** y pega el mensaje completo. Hazlo cuanto antes. |
| `Load balancer` o `ECS`: error de cuenta o de plan | Revisa el plan de tu cuenta (paso 1). Si continúa, abre un caso de soporte. |
| `Fargate`: 0 vCPU | **Service Quotas → AWS Fargate**: solicita un aumento de vCPU On-Demand. |
| `Identidad`: estás usando root | Entra con `taller` y repite `aws login`. |
| *Borra a mano...* | Busca en la consola el recurso indicado y elimínalo. |

El script no ejecuta contenedores: confirma que puedes crear los recursos, no todo el despliegue.

## Listo cuando

- [ ] Root y `taller` tienen MFA.
- [ ] La alerta de presupuesto está creada.
- [ ] `aws sts get-caller-identity` muestra el usuario `taller`.
- [ ] El script termina con `Cuenta lista para el taller.`
- [ ] El monolito funciona en tu equipo: [etapa 00](../00-monolito/).
