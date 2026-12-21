# 03 · Aplicaciones cloud native

**Objetivo:** sustituir la VM por un servicio de contenedores.

- ECR: publicar la imagen del backend.
- ECS/Fargate y ALB: desplegar la API. Usar Express Mode en el taller.
- S3 y CloudFront: distribuir el frontend desde un bucket privado.
- Cognito: delegar el inicio de sesión y validar tokens en FastAPI.

**Checkpoint:** aplicación autenticada y disponible mediante HTTPS.

Pendiente: adaptación de Cognito, frontend independiente y plantilla validada.
