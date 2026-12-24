# 06 · Cómputo replicado

**Objetivo:** pasar de un servidor a dos, en dos zonas, detrás de un balanceador, y comprobar que perder uno no pierde nada.

![Transición 05 → 06](../../docs/presentaciones/ampliadas/arquitectura/12%20-%2005%20a%2006%20Transicion.png)

![Estado 06](../../docs/presentaciones/ampliadas/arquitectura/13%20-%2006%20Arquitectura%20-%20Escalamiento.png)

## La decisión

**Problema.** Los datos, los archivos, la caché, la cola y los recordatorios ya no viven en la instancia. Pero sigue habiendo una sola: si falla, o si hay que actualizarla, la aplicación se cae.

**Alternativas.** Una sola instancia, si un rato de caída es aceptable y la carga cabe: es lo más barato y simple. Una instancia más grande, como solución temporal. Saltar esta etapa e ir directo a contenedores administrados (07) es válido; aquí la hacemos para poder comparar los dos modelos.

**Decisión.** Un Application Load Balancer (ALB) reparte el tráfico HTTP entre dos instancias iguales, en dos zonas, que mantiene un Auto Scaling group (ASG) a partir de una plantilla. Cada instancia sigue ejecutando Nginx y la aplicación con Compose.

| Ganamos | Asumimos |
|---|---|
| Una instancia puede caer o reemplazarse sin corte total. | El ALB y la segunda instancia cobran por hora. |
| Comprobaciones de salud y reemplazo automático. | Seguimos parchando Linux y Docker, ahora en dos máquinas. |
| Capacidad para crecer en horizontal. | El arranque de cada instancia hay que automatizarlo y probarlo. |

**Esto solo funciona porque antes sacamos el estado.** Con la base o los adjuntos en el disco, cada réplica mostraría tickets distintos. Y cuidado: dos zonas para el cómputo **no** hacen redundante a RDS ni a la caché, que siguen en una sola.

**Sesiones.** El login emite un token firmado con `JWT_SECRET`. Si cada réplica tuviera su propia clave, un inicio de sesión hecho en una fallaría en la otra. Todas leen la misma configuración de un secreto. No usamos *sticky sessions*: taparían el problema en lugar de resolverlo.

**HTTP sin cifrar.** Hasta la etapa 08 el balanceador atiende por HTTP. Por eso solo acepta **tu IP** y solo se usan las cuentas de demostración.

## Antes de empezar

- [Etapa 05](../05-recordatorios/) completa: la instancia ejecuta solo `web` y `app`.
- `probar.sh` pasa en la instancia.

## Consola

### 1. La configuración, fuera del servidor

En la instancia, muestra el `.env` que ya funciona. No compartas esta pantalla:

```bash
cat app/.env
```

**Secrets Manager → Store a new secret → Other type of secret → Plaintext**. Pega el contenido completo y cambia una línea:

```bash
BIND_ADDRESS=0.0.0.0
```

Así Nginx atiende al balanceador, no solo a `localhost`. Nómbralo `it-tickets/env`.

Después, en el rol `it-tickets-ec2`, agrega una política en línea `it-tickets-read-env` con `secretsmanager:GetSecretValue` sobre el ARN de ese secreto.

### 2. Security groups

**EC2 → Security Groups → Create security group**: `it-tickets-alb`, VPC del taller.

| Regla | Valor |
|---|---|
| Inbound | HTTP (80), origen **My IP** |
| Outbound | Custom TCP 8080, destino: security group `it-tickets-app` |

En `it-tickets-app`, agrega una regla de entrada: Custom TCP 8080, origen `it-tickets-alb`. Las instancias solo aceptan tráfico web del balanceador.

### 3. Target group y balanceador

**EC2 → Target groups → Create**: tipo **Instances**, nombre `it-tickets-ec2`, HTTP 8080, VPC del taller, health check `/api/health`. No registres instancias: lo hará el ASG.

**EC2 → Load balancers → Create → Application Load Balancer**:

| Campo | Valor |
|---|---|
| Name | `it-tickets` |
| Scheme | Internet-facing |
| Subnets | Las dos **públicas** |
| Security group | Solo `it-tickets-alb` |
| Listener | HTTP 80 → `it-tickets-ec2` |

`/api/health` responde si el proceso está vivo; no consulta la base. Si lo hiciera, una caída de RDS haría que el balanceador descartara todos los servidores a la vez.

### 4. Launch template

**EC2 → Launch templates → Create**:

| Campo | Valor |
|---|---|
| Name | `it-tickets` |
| AMI | Amazon Linux 2023, x86 |
| Instance type | `t3.small` |
| Key pair | `it-tickets` |
| Security group | `it-tickets-app` |
| Advanced network → Auto-assign public IP | Enable |
| IAM instance profile | `it-tickets-ec2` |
| Metadata response hop limit | 2 |

En **User data**:

```bash
#!/bin/bash
set -euxo pipefail
dnf install -y git
git clone https://github.com/DatzinDev/aws-cloud-native-workshop.git /opt/app
cd /opt/app
git checkout master
/opt/app/labs/06-escalamiento/arrancar.sh it-tickets/env
```

[`arrancar.sh`](arrancar.sh) instala Docker, escribe `.env` a partir del secreto y levanta Compose. Es todo lo que hiciste a mano en la etapa 01, sin intervención. En un despliegue real, fija un tag o un commit en lugar de `master`, para que una réplica creada la semana próxima ejecute el mismo código que las de hoy.

### 5. Auto Scaling group

**EC2 → Auto Scaling groups → Create**:

| Campo | Valor |
|---|---|
| Name | `it-tickets` |
| Launch template | `it-tickets`, versión Latest |
| Subnets | Las dos **públicas** |
| Load balancing | Attach to an existing target group: `it-tickets-ec2` |
| Health checks | Activa **Elastic Load Balancing**; grace period **600** segundos |
| Desired / Min / Max | 2 / 0 / 3 |
| Scaling policy | Target tracking, CPU media al 60 % |

El *grace period* da tiempo a que cada instancia instale Docker y compile las imágenes. El máximo de 3 es un techo de gasto.

En **Target groups → `it-tickets-ec2` → Targets**, espera a ver dos instancias `healthy`, una por zona. Tarda varios minutos.

### 6. Prueba

Copia el **DNS name** del balanceador. En tu equipo, con las contraseñas de demostración del `.env`:

```bash
export DEMO_USER_PASSWORD=<...> DEMO_IT_PASSWORD=<...>
./labs/00-monolito/probar.sh http://<DNS_DEL_ALB>
```

Mira cómo se reparten las peticiones:

```bash
for i in 1 2 3 4 5 6; do curl -sI http://<DNS_DEL_ALB>/ | grep -i x-served-by; done
```

Aparecen dos valores: cada uno es una réplica. Entra en el navegador, crea un ticket con adjunto y recarga varias veces: da igual qué réplica conteste, el ticket y el archivo están.

**Pierde un servidor.** EC2 → Instances → elige una de las dos `it-tickets-asg` → **Terminate**. La aplicación sigue respondiendo. En **Auto Scaling groups → Activity** verás cómo se lanza la sustituta.

Puede haber algún error durante unos segundos, hasta que el balanceador nota la caída: es una interrupción residual, no cero.

**Retira el servidor original.** Cuando todo pase, **detén** (Stop) la instancia `it-tickets` de la etapa 01. No la termines todavía: es tu vuelta atrás.

## AWS CLI

```bash
TG=$(aws elbv2 describe-target-groups --names it-tickets-ec2 --query 'TargetGroups[0].TargetGroupArn' --output text)
aws elbv2 describe-target-health --target-group-arn "$TG" \
  --query 'TargetHealthDescriptions[].{Instancia:Target.Id,Zona:Target.AvailabilityZone,Estado:TargetHealth.State}' --output table

aws autoscaling describe-auto-scaling-groups --auto-scaling-group-names it-tickets \
  --query 'AutoScalingGroups[0].{Deseadas:DesiredCapacity,Min:MinSize,Max:MaxSize,Instancias:Instances[].InstanceId}'

aws autoscaling describe-scaling-activities --auto-scaling-group-name it-tickets --max-items 5 \
  --query 'Activities[].{Cuando:StartTime,Que:Description,Estado:StatusCode}' --output table
```

Para apagar todo el cómputo sin borrar nada:

```bash
aws autoscaling set-desired-capacity --auto-scaling-group-name it-tickets --desired-capacity 0
```

## Terraform

[`terraform/`](terraform/) crea el secreto de configuración a partir de los outputs de las capas 02 a 05, el balanceador, la plantilla y el ASG:

```bash
cd labs/06-escalamiento/terraform
export TF_VAR_allowed_cidr="$(curl -s https://checkip.amazonaws.com)/32"
terraform init
terraform apply
terraform output app_url
```

| Archivo | Equivale a |
|---|---|
| `main.tf` | Paso 1 |
| `alb.tf` | Pasos 2 y 3 |
| `asg.tf` | Pasos 4 y 5 |

`JWT_SECRET` se genera y se guarda con valores efímeros y `_wo`: no queda en el estado. `terraform apply -var instances=0` apaga las instancias y conserva lo demás.

## Comprobación

- [ ] Dos targets `healthy`, en zonas distintas.
- [ ] `probar.sh` pasa contra el balanceador.
- [ ] `X-Served-By` muestra dos réplicas y la sesión funciona en ambas.
- [ ] Al terminar una instancia, la aplicación sigue y el ASG lanza otra.
- [ ] No hay cron ni worker en las instancias: `docker compose ps` muestra solo `web` y `app`.

## Volver atrás

Inicia la instancia original `it-tickets` y vuelve al túnel SSH; pon el ASG en 0. Los datos, las colas y los horarios no cambiaron: ambas formas de cómputo usan los mismos.

## Costo y limpieza

El ALB cobra por hora **y no se puede detener**; cada instancia cobra cómputo, disco e IP pública. Es la etapa donde más sube el gasto por hora. Consulta la [tabla de costos](../preparacion/README.md#cuánto-cuesta).

Entre prácticas, pon el ASG en 0. Si faltan varios días, elimina también el balanceador: se vuelve a crear en minutos.

Para eliminar la etapa: ASG, launch template, balanceador, target group, security group `it-tickets-alb`, la regla 8080 de `it-tickets-app` y el secreto `it-tickets/env`. Con Terraform, `terraform destroy` en esta carpeta.

## Problemas frecuentes

| Síntoma | Causa y solución |
|---|---|
| Los targets quedan `unhealthy` | Entra por SSH a una instancia y revisa `sudo tail -50 /var/log/cloud-init-output.log`. Suele ser el permiso del secreto o `BIND_ADDRESS` sin cambiar. |
| El ASG lanza y termina instancias sin parar | El *grace period* es corto y las mata antes de que terminen de arrancar. Súbelo a 600. |
| El navegador no abre el balanceador | Tu IP cambió: actualiza la regla HTTP de `it-tickets-alb`. |
| `502 Bad Gateway` | Nginx responde, pero la aplicación no arrancó. En la instancia: `cd /opt/app && sudo docker compose logs app`. |
| Tras iniciar sesión, algunas peticiones dan 401 | Las réplicas tienen `JWT_SECRET` distintos: no leyeron el mismo secreto. |
| `Define DEMO_USER_PASSWORD with at least 8 characters` | La base está vacía y el secreto no trae las contraseñas de demostración. Agrégalas al secreto. |

**Referencias:** [Auto Scaling con un balanceador](https://docs.aws.amazon.com/autoscaling/ec2/userguide/autoscaling-load-balancer.html) · [Health checks del ALB](https://docs.aws.amazon.com/elasticloadbalancing/latest/application/target-group-health-checks.html) · [Launch templates](https://docs.aws.amazon.com/autoscaling/ec2/userguide/launch-templates.html)

**Siguiente:** [07 · Contenedores administrados](../07-ecs-fargate/).
