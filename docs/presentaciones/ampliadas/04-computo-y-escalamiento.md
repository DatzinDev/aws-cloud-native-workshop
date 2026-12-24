# Cómputo y escalamiento

Datzin · Alejandro Zárate

Bloque 4 · De EC2 con Compose a contenedores administrados

Cada apartado corresponde a una diapositiva. Las láminas de V3 son el diseño objetivo del taller, no prueba de implementación.

---

## 39 · Cómputo y escalamiento

De EC2 con Compose a contenedores administrados

**Notas para instructor**

Presentar el bloque en relación con la evolución del proyecto. La duración no está fijada; adaptar la demostración y el ejercicio al grupo.

---

## 40 · Computing: máquinas virtuales o contenedores

La elección depende de cuánto control operativo queremos conservar

| Servicio | Qué es | Cuándo usarlo | Trade-off |
|---|---|---|---|
| ![AWS EC2](iconos/ec2.png) EC2 | VM administrada por el cliente | Rehost, acceso al host, cargas específicas | SO, parches, balanceo y capacidad |
| ![AWS ECS sobre EC2](iconos/ecs.png) ECS sobre EC2 | Orquestador ECS, capacidad EC2 propia | Contenedores estables, host/GPU/control | Gestionar clúster EC2 y utilización |
| ![AWS ECS sobre Fargate](iconos/fargate.png) ECS sobre Fargate | ECS programa tasks, AWS opera capacidad | API o workers empaquetados en contenedor | Costo vCPU/RAM, restricciones del host |
| ![AWS EKS](iconos/eks.png) EKS | Kubernetes administrado | Equipos que usan API/ecosistema Kubernetes | Complejidad, costo de clúster y operación |

**Decisión / idea clave:** Fargate es capacidad de cómputo; ECS es el orquestador.

**Notas para instructor**

ECS admite diferentes proveedores de capacidad, incluidas opciones administradas; la comparación se limita a los patrones de este curso. EKS puede usar distintas opciones de cómputo. EC2 da control directo de la VM; ECS no exige Fargate, y Fargate tampoco obliga a reescribir el monolito.

**Fuentes oficiales**

- https://docs.aws.amazon.com/decision-guides/latest/decision-guides/choosing-aws-compute-service.html

---

## 41 · Computing: ejecutar por evento o por trabajo

Otros modelos son útiles cuando no necesitas una API siempre encendida

| Servicio | Qué es | Cuándo usarlo | Trade-off |
|---|---|---|---|
| ![AWS Lambda estándar](iconos/lambda.png) Lambda estándar | Invocaciones bajo demanda | Eventos, validación, tareas cortas | Duración, arranque, límites, concurrencia |
| ![AWS AWS Batch](iconos/batch.png) AWS Batch | Colas y planificación de jobs | ETL por lotes, cómputo paralelo, entrenamiento | Arranque y gestión de colas/capacidad |
| ![AWS Fargate task](iconos/fargate.png) Fargate task | Contenedor que puede ejecutar un job | ETL o worker con runtime propio | Tiempo de aprovisionamiento y recursos |
| ![AWS EC2](iconos/ec2.png) EC2 | Host flexible con aceleradores | GPU, cómputo persistente, software especial | Admin del SO, capacidad y costo ocioso |

**Decisión / idea clave:** API FastAPI persistente → ECS; notificación puntual → Lambda.

**Notas para instructor**

La invocación estándar de Lambda dura hasta 15 minutos. Este curso no usa variantes especiales de Lambda; revisar límites según modo y fecha. Batch programa jobs que pueden utilizar distintas capacidades. La ventaja económica depende del perfil de uso y del costo de operación.

**Fuentes oficiales**

- https://docs.aws.amazon.com/decision-guides/latest/decision-guides/choosing-aws-compute-service.html

---

## 42 · Escalar vertical u horizontalmente

El primer paso es descubrir qué recurso está saturado y qué objetivo tenemos

**Vertical**
Más CPU/RAM a una instancia; implementación simple, límite del tamaño y foco de fallo.

**Horizontal**
Más instancias o tasks detrás de balanceador; requiere app stateless y estado externo.

**Autoscaling**
Métricas y política ajustan capacidad. Health checks detectan targets no saludables.

**Disponibilidad**
Distribuir cómputo entre AZ y probar failover. DB, caché y dependencias también deben tener diseño de recuperación.

**Decisión / idea clave:** No escalar por moda: medir demanda, latencia, CPU, conexiones y costo.

**Notas para instructor**

El caso inicial tiene pocas solicitudes; replicar compute se usa para enseñar HA y sustituibilidad. Explicar que no todas las cargas escalan linealmente y que el cuello de botella puede ser DB. Definir mínimo, máximo y métricas para no gastar sin control.

**Fuentes oficiales**

- https://docs.aws.amazon.com/decision-guides/latest/decision-guides/choosing-aws-compute-service.html
- https://docs.aws.amazon.com/wellarchitected/latest/framework/welcome.html

---

## 43 · Entrada de tráfico: ALB, NLB o API Gateway

Una entrada de red balancea tráfico; un gateway de API aplica capacidades de API

| Servicio | Qué es | Cuándo usarlo | Trade-off |
|---|---|---|---|
| ![AWS Application LB](iconos/alb.png) Application LB | HTTP/HTTPS, rutas por host o path | Web con réplicas ECS/EC2 | Costo activo; solo capacidades de L7 soportadas |
| ![AWS Network LB](iconos/nlb.png) Network LB | TCP/UDP/TLS, capa 4 | Protocolos no HTTP, IP estática según config. | Sin routing HTTP basado en path |
| ![AWS API Gateway](iconos/apigateway.png) API Gateway | Exponer y gestionar APIs | API pública, auth, throttling, integraciones | Límites, costos por uso y latencia |

**Decisión / idea clave:** Decisión: ALB para la API web que debemos replicar.

**Notas para instructor**

ALB y API Gateway no son excluyentes, pero evitar encadenarlos sin motivo. Diferenciar HTTP API y REST API de API Gateway: tienen distintos precios, autenticación y features; revisar cada caso. NLB no es reemplazo genérico si se requiere routing HTTP.

**Fuentes oficiales**

- https://docs.aws.amazon.com/elasticloadbalancing/
- https://docs.aws.amazon.com/apigateway/latest/developerguide/welcome.html

---

## 44 · 12 - 05 a 06 Transicion



![12 - 05 a 06 Transicion](arquitectura/12%20-%2005%20a%2006%20Transicion.png)

**Notas para instructor**

Rehost evoluciona a instancias equivalentes bajo ALB y Auto Scaling. Estado ya externo facilita reemplazarlas.

---

## 45 · 13 - 06 Arquitectura - Escalamiento



![13 - 06 Arquitectura - Escalamiento](arquitectura/13%20-%2006%20Arquitectura%20-%20Escalamiento.png)

**Notas para instructor**

Observar réplicas en AZ separadas. Validar health check, SG, despliegue y prueba de reemplazo sin perder adjuntos. No inferir Multi-AZ de RDS por AZ de EC2.

---

## 46 · Docker, ECR, ECS y Fargate: cuatro capas

La aplicación sigue siendo un contenedor, pero cambia el responsable del host

**Dockerfile / OCI**
Construye imagen reproducible de la app, igual para desarrollo y producción.

**ECR**
Registro privado que almacena versiones de imágenes y permite escaneo según configuración.

**ECS**
Task definition describe imagen, CPU, memoria, variables, permisos y logs. Service mantiene número de tasks.

**Fargate**
Proporciona cómputo administrado para ejecutar las tasks, sin que operemos las VMs.

**Decisión / idea clave:** Compose deja de orquestar producción en la etapa 07; sigue útil en local.

**Notas para instructor**

Explicar task role (permisos del código) vs task execution role (pull de imagen, logs, secretos según configuración). Las imágenes se publican a ECR. No ejecutar Postgres/RabbitMQ en Fargate solo para mantener Compose.

**Fuentes oficiales**

- https://docs.aws.amazon.com/decision-guides/latest/decision-guides/choosing-aws-compute-service.html
- https://docs.aws.amazon.com/AmazonECS/latest/developerguide/Welcome.html
- https://docs.aws.amazon.com/AmazonECR/latest/userguide/what-is-ecr.html

---

## 47 · Fargate, EC2 o Lambda para FastAPI

El mismo backend puede desplegarse de varias formas; elegimos por requisitos

**EC2+Compose**
Pocos usuarios, equipo pequeño, necesidad de control. Costo fijo y gestión del host.

**ECS+Fargate**
API continua con contenedor existente; revisiones y réplica sin gestionar host. Pago por duración/recursos.

**API Gateway+Lambda**
Tráfico esporádico, endpoints cortos y event-driven. Requiere adaptar integración y conexiones.

**¿Qué medimos?**
Perfil de requests, duración, concurrencia, memoria, cold starts, mantenimiento y costo total.

**Decisión / idea clave:** Decisión didáctica: FastAPI conserva su modelo de servidor y usa ECS/Fargate.

**Notas para instructor**

No afirmar que Lambda es insuficiente para APIs. Puede servir FastAPI mediante adaptadores; evaluar límites de integración, concurrencia, conexiones a BD y cold starts. Con uso sostenido y alta densidad, ECS/EC2 puede ser económicamente favorable. Fargate para simplificar operación de host, no por obligación.

**Fuentes oficiales**

- https://docs.aws.amazon.com/decision-guides/latest/decision-guides/choosing-aws-compute-service.html
- https://docs.aws.amazon.com/apigateway/latest/developerguide/welcome.html

---

## 48 · 14 - 06 a 07 Transicion



![14 - 06 a 07 Transicion](arquitectura/14%20-%2006%20a%2007%20Transicion.png)

**Notas para instructor**

Retiramos nuestras EC2 y ASG para la app. ECR guarda imagen, ECS administra tasks y Fargate la capacidad; el ALB permanece.

---

## 49 · 15 - 07 Arquitectura - ECS Fargate



![15 - 07 Arquitectura - ECS Fargate](arquitectura/15%20-%2007%20Arquitectura%20-%20ECS%20Fargate.png)

**Notas para instructor**

Dockerfile se conserva; Compose solo para desarrollo local. Revisar que tasks tienen salida necesaria a ECR, logs y servicios. NAT o endpoints implican costos.

---

## 50 · Práctica 04: reemplazar réplicas sin perder estado

Comparar dos modelos de operación, no solo desplegar contenedores

**Consola**
Configurar ALB, ASG y probar reemplazo. Después crear ECR, task definition y ECS Service.

**CLI**
Publicar imagen versionada; consultar tareas y forzar nuevo deployment.

**Terraform**
Declarar ALB, launch template y Auto Scaling group; después repositorios, roles, task definition, servicio y la regla del listener que hace el corte.

**Evidencia**
Ejecutar nueva versión, terminar una instancia/task, revisar health y persistencia del ticket.

**Decisión / idea clave:** Retirar EC2/ASG cuando Fargate ya recibe el tráfico y pasa las pruebas.

**Notas para instructor**

Guías: [labs/06-escalamiento](../../../labs/06-escalamiento/) y [labs/07-ecs-fargate](../../../labs/07-ecs-fargate/). El corte es una regla del listener hacia las tareas; borrarla es la vuelta atrás. Instancias y tareas usan subnets públicas con IP propia para salir, y el balanceador atiende HTTP solo a la IP del participante hasta la etapa 08. La cabecera `X-Served-By` muestra qué réplica respondió.

---
