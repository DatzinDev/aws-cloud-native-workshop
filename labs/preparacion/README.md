# 00 · Preparación

**Objetivo:** llegar a la primera sesión con la cuenta y las herramientas listas.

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

**Billing and Cost Management → Budgets → Create budget → Monthly cost budget**: 10 USD y tu correo.

> La alerta avisa; **no detiene el gasto**. Al terminar cada sesión, sigue los pasos de limpieza.

### Cuánto cuesta el taller

Estimación por participante en `us-east-1`, sin créditos ni impuestos, eliminando todo al terminar la sesión 4:

| Calendario | Todo encendido | Pausando entre sesiones |
|---|---:|---:|
| Días consecutivos | 4 USD | 2 USD |
| Una sesión por semana | 26 USD | 9 USD |

Lo que más pesa cobra **por hora, aunque nadie use la aplicación**:

| Recurso | USD por hora |
|---|---:|
| ALB con sus dos IP públicas | 0.033, más un poco según el tráfico |
| EC2 `t3.small` con IP pública y disco | 0.028 |
| RDS `db.t4g.micro` con 20 GB | 0.019 |
| Tarea de Fargate con IP pública | 0.017 |

Si olvidas limpiar después de la sesión 4, pagarás casi **2 USD al día**. El uso de S3, CloudFront, Cognito, SQS, Lambda, SES y Scheduler en estas prácticas debería sumar centavos o menos.

Pausar significa detener EC2 y RDS y poner ECS en 0 tareas; cada lab lo explica al final. El ALB no se puede detener. Consulta los precios vigentes de [EC2](https://aws.amazon.com/ec2/pricing/on-demand/), [RDS](https://aws.amazon.com/rds/postgresql/pricing/), [ELB](https://aws.amazon.com/elasticloadbalancing/pricing/) y [Fargate](https://aws.amazon.com/fargate/pricing/).

## 4. Herramientas

| Herramienta | Comprobar | Instalación |
|---|---|---|
| Git y cliente SSH | `git --version` · `ssh -V` | Paquetes de tu sistema |
| Docker con Compose y Buildx | `docker compose version` · `docker buildx version` | [Docker](https://docs.docker.com/get-started/get-docker/) |
| AWS CLI 2.32 o posterior | `aws --version` | [AWS CLI](https://docs.aws.amazon.com/cli/latest/userguide/getting-started-install.html) |
| Terraform 1.11 o posterior | `terraform version` | [Terraform](https://developer.hashicorp.com/terraform/install) |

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
./labs/00-preparacion/comprobar-cuenta.sh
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
- [ ] El monolito funciona en tu equipo con las [instrucciones del README](../../README.md#ejecutar-el-monolito).
