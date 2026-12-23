# Sesión 01 — Primer despliegue en AWS

**4 de enero de 2027 | 18:00–20:00 h (Guadalajara) | Alejandro Zárate · Datzin**

[Presentación en PDF](01-primer-despliegue.pdf) · [Original editable](https://chatgpt.com/space/page_454290dbef288191bbcd301b81f3ac34)

Guion editable de la presentación, con el contenido y las notas del instructor. Los diagramas se describen como relaciones lógicas; la composición visual se conserva en el PDF. Los ejemplos de CLI y Terraform son material didáctico, no un laboratorio ya validado.

## 01. Primer despliegue en AWS

*De un servidor Linux a una instancia EC2*


**Notas del instructor**

- Presenta el objetivo: en cuatro sesiones el mismo gestor de tickets cambiará de infraestructura, no de propósito.
- El laboratorio inicial está implementado en el repositorio. El despliegue AWS aún debe ensayarse.

---

## 02. El recorrido del taller

*Un sistema de tickets, cuatro etapas de modernización*

- **01 · EC2**: Servidor Linux + Docker Compose
- **02 · RDS y S3**: Datos y adjuntos administrados
- **03 · ECS Fargate**: Contenedores, acceso e identidad
- **04 · Eventos**: Correo y recordatorios asíncronos

> Hoy: desplegar el monolito en una instancia y entender qué controlamos.

**Notas del instructor**

- Cada sesión: 15 min conceptos, 65 min consola, 15 min CLI, 20 min Terraform y 5 min comprobación.
- Usaremos la consola para entender recursos y luego revisaremos el equivalente en código.

---

## 03. El sistema que vamos a desplegar

*IT Tickets: una aplicación pequeña y un flujo completo*

### User

- **Crear ticket**: Asunto, descripción y archivos adjuntos.
- **Consultar sus tickets**: Consultar estado, agregar comentarios y descargar sus archivos.

### IT

- **Atender solicitudes**: Consultar tickets, establecer prioridad y responder.
- **Resolver tickets**: Cambiar estado y conservar el historial.


> React + FastAPI + PostgreSQL + almacenamiento local.

**Notas del instructor**

- Abrir el repositorio y mostrar brevemente backend, frontend, compose.yaml y README.
- Demostrar un ticket creado por User y resuelto por IT antes de migrar.

**Fuentes**

- https://github.com/zamax14/aws-cloud-native-workshop

---

## 04. Región, zona y red

*Una VPC organiza dónde viven y cómo se comunican los recursos*

Una VPC en una región contiene dos zonas de disponibilidad, con una subnet pública y una privada por zona. El equipo del participante accede a EC2 mediante conexión restringida.

**Componentes:**

- **Tu equipo**: SSH / navegador
- **Subnet pública**: EC2 y acceso restringido
- **Subnet pública**: Para ALB en la sesión 3
- **Subnet privada**: Para RDS
- **Subnet privada**: Para RDS

**Límites del diagrama:** REGIÓN AWS / VPC del taller; ZONA A; ZONA B

> La Internet Gateway y la tabla de rutas dan salida a las subnets públicas.

**Notas del instructor**

- Elegir una región común antes de comenzar. Crear VPC, dos zonas y dos subnets públicas y privadas para reutilizar en sesiones 2 y 3.
- La red privada para RDS no requiere salida a internet. Las reglas de seguridad controlan el tráfico de los recursos.

**Fuentes**

- https://docs.aws.amazon.com/vpc/latest/userguide/what-is-amazon-vpc.html
- https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/USER_VPC.WorkingWithRDSInstanceinaVPC.html

---

## 05. Identidad y permisos

*En AWS hay permisos del operador y permisos de la aplicación*

- **Cuenta — Usuario o rol de trabajo**: Evita operar como root. Usa MFA y credenciales temporales cuando sea posible.
- **IAM — Política de permisos**: Define acciones y recursos que una identidad puede usar.
- **Rol EC2 — Permisos del workload**: Asignaremos un rol a la instancia para el acceso a S3 y Secrets Manager.
- **Security group — Reglas de tráfico**: SSH desde tu IP. PostgreSQL y el puerto de la app sin exposición pública.

> IAM autoriza llamadas a AWS; el security group controla conexiones de red.

**Notas del instructor**

- Enseñar Billing y Budgets. Una alerta de presupuesto no limita automáticamente todos los gastos.
- Comprobar los permisos disponibles de los asistentes. Usar solo datos y credenciales de prueba.

**Fuentes**

- https://docs.aws.amazon.com/IAM/latest/UserGuide/best-practices.html
- https://docs.aws.amazon.com/vpc/latest/userguide/vpc-security-groups.html

---

## 06. Arquitectura de la sesión 1

*El sistema corre completo en una instancia EC2*

Navegador → túnel SSH → React + FastAPI → PostgreSQL y volumen de adjuntos. Todos los componentes residen en EC2, dentro de la VPC.

**Componentes:**

- **Navegador**: Túnel SSH
- **React + FastAPI**: Puerto local 8080
- **PostgreSQL**: Contenedor + volumen
- **Adjuntos**: Volumen de archivos

**Límites del diagrama:** VPC / SUBNET PÚBLICA / EC2; DOCKER COMPOSE

> El código, la base y los archivos comparten la misma máquina.

**Notas del instructor**

- El README publica 8080 solamente en localhost. Desde el equipo local usar SSH con forward del puerto 8080 a localhost:8080 de la instancia.
- No abrir PostgreSQL, ni exponer directamente la app demo a Internet.

**Fuentes**

- https://github.com/zamax14/aws-cloud-native-workshop

---

## 07. Laboratorio en AWS Console

*65 min de práctica guiada*

1. **Cuenta y región**: Localiza IAM, EC2, VPC y Billing. Configura una alerta de costo.
2. **VPC y subnets**: Crea la red y sus rutas. Identifica zonas y subnets.
3. **EC2**: Elige Linux, tamaño de laboratorio, disco y clave SSH.
4. **Security group**: Permite SSH únicamente desde tu IP. Sin acceso público a 8080 o 5432.
5. **Docker Compose**: Conéctate por SSH, prepara Docker, clona el repo y arranca.
6. **Prueba**: Abre el túnel SSH, verifica /docs y crea un ticket.

> Consola: ubica la instancia, la red, sus permisos y su estado.

**Notas del instructor**

- Instalar Docker/Compose con instrucciones del sistema operativo elegido y clonar el repositorio autenticándose de forma segura. No copiar un token al historial.
- Usar cp .env.example .env, reemplazar credenciales de demo y docker compose up --build -d. No dejar secretos en comandos compartidos.

---

## 08. AWS CLI: operar la instancia

*15 min para comprobar identidad, listar recursos y consultar su estado*

```bash
aws sts get-caller-identity
aws configure list

aws ec2 describe-instances \
  --filters Name=tag:Name,Values=it-tickets

aws ec2 describe-instance-status \
  --instance-ids <INSTANCE_ID>
```

**Qué debes reconocer**

- Cuenta, ARN y región activa.
- Instance ID, dirección y estado.
- La consola y el CLI operan sobre los mismos recursos.

> Prerrequisito: perfil autenticado y región configurada.

**Notas del instructor**

- Preferir IAM Identity Center/credenciales temporales según la cuenta. No crear claves permanentes de root.
- Sustituir INSTANCE_ID antes de ejecutar. Etiquetar EC2 como it-tickets.

**Fuentes**

- https://docs.aws.amazon.com/cli/latest/reference/sts/get-caller-identity.html
- https://docs.aws.amazon.com/cli/latest/userguide/cli-configure-files.html

---

## 09. Terraform: la infraestructura como código

*20 min para revisar HCL, estado y el ciclo de plan y apply*

```hcl
provider "aws" {
  region = var.region
}

resource "aws_instance" "tickets" {
  ami           = var.ami_id
  instance_type = var.instance_type
  subnet_id     = var.subnet_id
}
```

**Ciclo de trabajo**

- terraform init: inicializa providers.
- terraform plan: revisa los cambios.
- terraform apply: ejecuta el plan aprobado.

> Fragmento HCL ilustrativo. No crees un duplicado del servidor manual.

**Notas del instructor**

- Mostrar una plantilla completa en el ensayo, con red, security group, tags, IAM y variables. El fragmento no basta para un despliegue.
- Mostrar plan en un entorno de demostración o crear recurso efímero. No aplicar sobre los recursos manuales sin importar.

**Fuentes**

- https://developer.hashicorp.com/terraform/cli/commands/plan
- https://developer.hashicorp.com/terraform/cli/commands/apply

---

## 10. Comprobación de la sesión

### Evidencia del laboratorio

- [ ] EC2 accesible por SSH restringido
- [ ] App abre mediante el túnel
- [ ] User crea ticket e IT lo resuelve
- [ ] CLI identifica cuenta e instancia

### Control de costos

- EC2, EBS e IPv4 pública pueden generar cargos.
- Detén EC2 si no necesitas mantenerla activa; revisa los recursos que siguen facturando.
- Conserva la VPC y los datos para la sesión 2.

> Mañana: la misma instancia, pero con PostgreSQL y adjuntos externos.

**Notas del instructor**

- No eliminar volúmenes que contengan los datos de práctica. Guardar IDs, región y nombres de recursos.
- Usar la alerta de presupuesto y revisar recursos activos. La tarifa final depende de región y uso.

---
