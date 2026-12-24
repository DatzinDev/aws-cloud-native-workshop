# Fuentes primarias y verificación

Documentación oficial de AWS consultada para contrastar mecanismos y trade-offs. La oferta, nombres, cuotas, precios y disponibilidad regional pueden cambiar; verificar en el momento de producir cada lab. Las elecciones concretas de la arquitectura son proposiciones didácticas, no recomendaciones universales de AWS.

- **AWS Prescriptive Guidance · estrategias de migración:** https://docs.aws.amazon.com/prescriptive-guidance/latest/large-migration-guide/migration-strategies.html
- **Amazon EBS · volúmenes y AZ:** https://docs.aws.amazon.com/ebs/latest/userguide/ebs-volumes.html
- **AWS · acceso privado a servicios desde VPC:** https://docs.aws.amazon.com/prescriptive-guidance/latest/secure-outbound-network-traffic/accessing-aws-resources.html
- **RDS · DB instances en una VPC:** https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/USER_VPC.WorkingWithRDSInstanceinaVPC.html
- **S3 · gateway endpoint para VPC:** https://docs.aws.amazon.com/vpc/latest/privatelink/vpc-endpoints-s3.html
- **ElastiCache · motores y caché administrada:** https://docs.aws.amazon.com/AmazonElastiCache/latest/dg/WhatIs.html
- **ElastiCache · estrategias de caché y TTL (principios cache-aside):** https://docs.aws.amazon.com/AmazonElastiCache/latest/dg/Strategies.html
- **AWS Lambda · consumo SQS, entrega al menos una vez e idempotencia:** https://docs.aws.amazon.com/lambda/latest/dg/with-sqs.html
- **AWS Lambda · visibilidad, timeout y event source mapping SQS:** https://docs.aws.amazon.com/lambda/latest/dg/services-sqs-configure.html
- **SES · sandbox y acceso a producción:** https://docs.aws.amazon.com/ses/latest/dg/request-production-access.html
- **EventBridge Scheduler · tipos de horarios:** https://docs.aws.amazon.com/scheduler/latest/UserGuide/schedule-types.html
- **EventBridge Scheduler · borrado automático:** https://docs.aws.amazon.com/scheduler/latest/UserGuide/managing-schedule-delete.html
- **Lambda · acceso a recursos en nuestra VPC:** https://docs.aws.amazon.com/lambda/latest/dg/configuration-vpc.html
- **EC2 Auto Scaling · balanceador y health checks:** https://docs.aws.amazon.com/autoscaling/ec2/userguide/examples-elastic-load-balancing-aws-cli.html
- **ECS · crear tareas Fargate:** https://docs.aws.amazon.com/AmazonECS/latest/developerguide/getting-started-fargate.html
- **ECS · roles IAM:** https://docs.aws.amazon.com/AmazonECS/latest/developerguide/ecs-iam-role-overview.html
- **CloudFront · acceso privado a S3 con OAC:** https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/private-content-restricting-access-to-s3.html
- **CloudFront · Authorization y políticas de cache:** https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/add-origin-custom-headers.html
- **Cognito · verificar JWT:** https://docs.aws.amazon.com/cognito/latest/developerguide/amazon-cognito-user-pools-using-tokens-verifying-a-jwt.html
- **API Gateway · HTTP API:** https://docs.aws.amazon.com/apigateway/latest/developerguide/http-api.html
- **AWS Pricing Calculator · estimación por región y horas:** https://calculator.aws/
- **RDS · backups automatizados:** https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/USER_WorkingWithAutomatedBackups.html

## Material de partida
- [Repositorio del taller](https://github.com/DatzinDev/aws-cloud-native-workshop).
- [Arquitectura V3](../presentaciones/ampliadas/arquitectura/): 21 láminas, la referencia visual acordada. Son diagramas lógicos, no planos de red.
