# Sesión 03 — Aplicaciones cloud native

**Alejandro Zárate · Datzin**

[Presentación en PDF](03-cloud-native.pdf)

Guion editable de la presentación, con el contenido y las notas del instructor. Los diagramas se describen como relaciones lógicas; la composición visual se conserva en el PDF. Los ejemplos de CLI y Terraform son material didáctico, no un laboratorio ya validado.

## 01. Aplicaciones cloud native

*ECR, ECS Fargate, ALB, CloudFront y Cognito*


**Notas del instructor**

- Esta es la sesión más densa. Priorizar que los alumnos creen ECR/ECS y entiendan ALB. Mostrar configuración preparada de Cognito y distribución CloudFront.

---

## 02. De administrar Linux a ejecutar contenedores

*El contenedor sigue siendo el mismo producto, pero cambia su operación*

### EC2

- **Máquina virtual**: Seleccionar sistema operativo y aplicar mantenimiento.
- **Docker Compose**: Ejecutar contenedor en una máquina concreta.
- **Disponibilidad**: Gestionar reemplazo y balanceo por nuestra cuenta.

### ECS Fargate

- **Task definition**: Imagen, CPU, memoria, puerto y permisos.
- **Service**: Mantiene el número deseado de tareas.
- **Load balancer**: Dirige tráfico a tareas registradas y saludables.


> Fargate gestiona servidores; nosotros seguimos gestionando la aplicación.

**Notas del instructor**

- Fargate no es un orquestador independiente: ECS administra tareas, Fargate proporciona capacidad de ejecución.
- Mantener el sistema como monolito modular; no separar por microservicios por moda.

**Fuentes**

- https://docs.aws.amazon.com/AmazonECS/latest/developerguide/task_definition_parameters.html

---

## 03. Arquitectura de la sesión 3

*Mantenemos RDS y S3, y reemplazamos el servidor de aplicaciones*

Cognito User Pool → JWT al navegador. Navegador → CloudFront → ALB → ECS Fargate → RDS. ECR proporciona la imagen a ECS; ECS usa S3 y Secrets Manager mediante su task role.

**Componentes:**

- **Cliente**: Navegador
- **CloudFront**: HTTPS viewer
- **ALB**: Target IP
- **ECS Fargate**: App / tarea
- **RDS**: Subnet privada
- **ECR**: Imagen
- **Cognito User Pool**: Login y tokens JWT
- **S3 + Secrets Manager**: APIs regionales con task role

**Límites del diagrama:** VPC: ALB, COMPUTE Y BASE PRIVADA

> La sesión 3 conserva el estado fuera de las tareas reemplazables.

**Notas del instructor**

- Diagrama lógico: ECR, S3 y Secrets Manager son servicios regionales, fuera del límite de la VPC. Cognito y CloudFront ofrecen endpoints públicos.
- Para el lab, usar dos subnets públicas para ALB. Tareas con egress a AWS mediante configuración preparada; no abrir el puerto de la tarea a Internet. Producción: tareas privadas y conectividad de salida planificada.
- CloudFront: HTTPS al cliente, origin policy adecuada para autorización; TLS también hacia el origen en producción.

**Fuentes**

- https://docs.aws.amazon.com/AmazonECS/latest/developerguide/task_definition_parameters.html
- https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/add-origin-custom-headers.html

---

## 04. De la imagen al servicio

*ECR almacena la imagen y ECS decide qué tareas deben estar en ejecución*

Docker build → ECR → task definition → ECS service. Task role y execution role tienen permisos distintos.

**Componentes:**

- **Docker build**: Imagen versionada
- **ECR**: Repositorio privado
- **Task definition**: Imagen, CPU, RAM, puerto
- **ECS service**: Desired count = 1
- **Task role / execution role**: Permisos de la app / pull de imagen y logs

> Un nuevo tag de imagen + revisión de task definition permiten desplegar otra versión.

**Notas del instructor**

- Distinguir task execution role (agente ECS, ECR y logs) de task role (llamadas AWS desde el código). Nuestra aplicación lee el secreto con el task role; ECS también podría inyectarlo con el execution role.
- El laboratorio crea una tarea para minimizar consumo, no pretende demostrar alta disponibilidad real.

**Fuentes**

- https://docs.aws.amazon.com/AmazonECS/latest/developerguide/task_definition_parameters.html
- https://docs.aws.amazon.com/AmazonECR/latest/userguide/docker-push-ecr-image.html

---

## 05. Entrada y autenticación

*Balancear tráfico y validar identidad son responsabilidades distintas*

### ALB + CloudFront

- **ALB**: Target group IP y health check de la API.
- **CloudFront**: HTTPS para el navegador; distribución hacia ALB.
- **API**: Desactivar caché de respuestas privadas y reenviar Authorization.

### Amazon Cognito

- **User Pool**: Grupos User e IT y usuarios de prueba.
- **App client**: Authorization code + PKCE, callback HTTPS.
- **Backend**: Verifica firma, issuer, expiración, client_id y token_use. Autoriza grupos.


> Cognito autentica. FastAPI decide qué puede hacer cada usuario.

**Notas del instructor**

- El frontend público no debe incluir un client secret. Validar el access token esperado y la claim cognito:groups. Asociar los tickets al sub estable y el grupo al rol.
- Preparar callback CloudFront y Cognito antes de clase. Para producción, exigir TLS al origen y bloquear acceso directo innecesario a ALB.

**Fuentes**

- https://docs.aws.amazon.com/cognito/latest/developerguide/using-pkce-in-authorization-code.html
- https://docs.aws.amazon.com/cognito/latest/developerguide/amazon-cognito-user-pools-using-tokens-verifying-a-jwt.html
- https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/add-origin-custom-headers.html

---

## 06. Laboratorio en AWS Console

*65 min de práctica; Cognito y CloudFront con apoyo del instructor*

1. **ECR**: Crear repositorio y publicar la imagen con CLI (ver siguiente diapositiva).
2. **ALB**: Crear listener, target group IP y health check.
3. **Cognito / CloudFront**: Configurar User Pool, app client, grupos y callback. Demo guiada.
4. **Task definition**: Seleccionar Fargate, imagen, CPU, memoria, puerto y roles.
5. **ECS service**: Desplegar una tarea y revisar eventos y estado saludable.
6. **Prueba**: Login User e IT, ticket, adjunto y resolución por HTTPS.

> Si la distribución tarda, validar primero el ALB; mantener el flujo Cognito como demo.

**Notas del instructor**

- El orden importa: la task definition necesita los valores de Cognito, y Cognito, el dominio de CloudFront.
- El backend ya soporta Cognito mediante variables de entorno. Pedir a los alumnos que construyan la imagen antes de clase; en directo solo se publica.
- Usar DB privada y permitir 5432 desde SG de ECS además del EC2 previo hasta completar la migración. Retirar el acceso anterior una vez confirmado.

---

## 07. AWS CLI: publicar la imagen

*15 min para observar autenticación de Docker y publicación al registro*

```bash
aws ecr get-login-password | \
  docker login --username AWS \
  --password-stdin <REGISTRY>

docker build -t it-tickets:lab .
docker tag it-tickets:lab <IMAGE_URI>:lab
docker push <IMAGE_URI>:lab
```

**Qué debes reconocer**

- Registry: cuenta y región.
- Image URI: registro y nombre del repositorio.
- Tag: versión usada por la task definition.

> El CLI autentica Docker y Docker publica el artefacto.

**Notas del instructor**

- Sustituir REGISTRY e IMAGE_URI, ya creado en ECR. Si el host es ARM y la tarea x86, acordar plataforma; usar buildx o imagen multi-arquitectura.
- No reutilizar latest como única referencia de versión para la demo.

**Fuentes**

- https://docs.aws.amazon.com/AmazonECR/latest/userguide/docker-push-ecr-image.html

---

## 08. Terraform: plataforma de contenedores

*20 min para revisar la composición de un deployment*

```hcl
# Recursos del laboratorio
aws_ecr_repository
aws_ecs_cluster
aws_ecs_task_definition
aws_ecs_service
aws_lb / aws_lb_target_group
aws_cloudfront_distribution
aws_cognito_user_pool
```

**Plan de automatización**

- Variables de imagen, red y roles.
- Dependencias entre ALB y ECS.
- Outputs: URL, registry y User Pool ID.

> Revisar la plantilla completa en lugar de duplicar el entorno manual.

**Notas del instructor**

- El listado son tipos de recursos, no código HCL ejecutable. Mostrar también roles, listeners, SG, log group y app client en la plantilla real.
- Revisar plan y explicar qué actualiza la task definition. Aplicar solo a un entorno de demo autorizado.

**Fuentes**

- https://developer.hashicorp.com/terraform/cli/commands/plan

---

## 09. Comprobación de la sesión

### Evidencia del laboratorio

- [ ] Imagen versionada visible en ECR
- [ ] ECS task RUNNING y target saludable
- [ ] Login y roles User/IT verificados
- [ ] Flujo de tickets funciona sin EC2

### Control de costos

- Fargate, ALB y direcciones IPv4 pueden cobrar mientras estén activos.
- CloudFront, Cognito y ECR dependen del uso y configuración.
- Retira EC2 cuando el servicio nuevo funcione; conserva datos necesarios.

> Próxima sesión: separar correo y recordatorios del flujo de solicitudes.

**Notas del instructor**

- Si CloudFront está propagando, completar el checkpoint después; el despliegue de ECS puede verificarse en consola antes.
- No confundir estado RUNNING de la task con salud de la aplicación: revisar target group y logs.

---
