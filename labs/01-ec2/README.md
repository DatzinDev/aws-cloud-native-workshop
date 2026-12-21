# 01 · Primer despliegue en AWS

**Objetivo:** ejecutar en una instancia EC2 el monolito que ya funciona localmente.

- IAM: rol de la instancia y acceso al entorno.
- VPC: subnet, routing y security groups.
- EC2: Amazon Linux 2023, Docker y Docker Compose.
- Despliegue: construir la imagen y arrancar PostgreSQL y la aplicación.
- Validación: iniciar sesión con User, crear un ticket, añadir un adjunto y resolverlo con IT.

El acceso debe realizarse mediante una conexión controlada (por ejemplo, port forwarding con Session Manager); no publicar las credenciales de demo.

**Checkpoint:** aplicación operativa en EC2. Las instrucciones AWS se completarán tras probar el laboratorio.
