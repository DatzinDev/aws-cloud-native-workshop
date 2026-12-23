# 03 · Aplicaciones cloud native

**Objetivo:** sustituir la VM por un servicio de contenedores.

- ECR: publicar la imagen del backend.
- ECS/Fargate y ALB: crear task definition, service y balanceador para la misma imagen, que incluye API y frontend.
- CloudFront: dar acceso HTTPS delante del ALB.
- Cognito: delegar el inicio de sesión y validar tokens en FastAPI.

**Checkpoint:** aplicación autenticada y disponible mediante HTTPS.

Pendiente: adaptación de Cognito y plantilla validada.
