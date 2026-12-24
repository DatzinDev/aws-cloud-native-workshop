# Frontend e identidad

Datzin · Alejandro Zárate

Bloque 5 · Desacoplar React y delegar el inicio de sesión

Cada apartado corresponde a una diapositiva. Las láminas de V3 son el diseño objetivo del taller, no prueba de implementación.

---

## 51 · Frontend e identidad

Desacoplar React y delegar el inicio de sesión

**Notas para instructor**

Presentar el bloque en relación con la evolución del proyecto. La duración no está fijada; adaptar la demostración y el ejercicio al grupo.

---

## 52 · Frontend: dónde servir React

Una aplicación SPA genera archivos estáticos; SSR tiene otro patrón de ejecución

| Servicio | Qué es | Cuándo usarlo | Trade-off |
|---|---|---|---|
| ![AWS S3 + CloudFront](iconos/s3.png) S3 + CloudFront | Objetos estáticos como origen de CDN | React SPA, distribución global y caché | Invalidación, rutas SPA, origen privado |
| ![AWS Amplify Hosting](iconos/amplify.png) Amplify Hosting | Build y hosting administrado | Despliegue integrado desde repo | Modelo y límites de plataforma; menos control |
| ![AWS ECS / ALB](iconos/ecs.png) ECS / ALB | Servir frontend junto a backend o SSR | Una unidad de despliegue o SSR específico | Escala recursos de app para assets |
| ![AWS CloudFront](iconos/cloudfront.png) CloudFront | CDN/reverse proxy con múltiples orígenes | Caché, TLS y edge delante de varios orígenes | Política de caché y origen deben ser correctos |

**Decisión / idea clave:** Decisión: React estático en S3 privado, CloudFront como entrada.

**Notas para instructor**

CloudFront puede servir /api/* desde ALB y assets desde S3. S3 website endpoint es distinto del origen S3 privado con OAC. Una SPA necesita manejar deep links sin devolver index.html ante errores API. Si hay SSR, evaluar cómputo o hosting de SSR compatible.

**Fuentes oficiales**

- https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/Introduction.html
- https://docs.aws.amazon.com/amplify/latest/userguide/welcome.html

---

## 53 · CloudFront: dos orígenes, una entrada

El navegador ya no descarga el frontend desde la task de FastAPI

**Assets React**
CloudFront consulta bucket privado con Origin Access Control; cachear JS/CSS versionados.

**API dinámica**
Comportamiento /api/* hacia ALB; reenviar auth y evitar cachear respuestas privadas.

**HTTPS y DNS**
Certificado TLS (ACM según configuración), dominio con Route 53 u otro DNS.

**Despliegue**
Publicar build e invalidar index.html cuando aplique. Compatibilidad API y frontend.

**Decisión / idea clave:** Bucket del frontend y bucket de adjuntos tienen usos y políticas diferentes.

**Notas para instructor**

OAC restringe origen S3; no abrir bucket por comodidad. Para solicitudes privadas, no cachear salvo diseño riguroso de claves y autorización. El origen ALB necesita protección según diseño y no debe eludir controles de seguridad. No meter tokens secretos en JS.

**Fuentes oficiales**

- https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/Introduction.html
- https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/private-content-restricting-access-to-s3.html

---

## 54 · 16 - 07 a 08 Transicion



![16 - 07 a 08 Transicion](arquitectura/16%20-%2007%20a%2008%20Transicion.png)

**Notas para instructor**

React y Nginx dejan el task de producción cuando el build se sirve por CloudFront/S3. El API backend sigue en ECS/Fargate.

---

## 55 · 17 - 08 Arquitectura - Frontend



![17 - 08 Arquitectura - Frontend](arquitectura/17%20-%2008%20Arquitectura%20-%20Frontend.png)

**Notas para instructor**

Verificar rutas SPA, API, archivos y políticas. Los adjuntos conservan su propio bucket; frontend tiene otro propósito.

---

## 56 · Identidad: quién autentica a quién

IAM, Cognito e identidad propia resuelven problemas diferentes

| Servicio | Qué es | Cuándo usarlo | Trade-off |
|---|---|---|---|
| ![AWS Cognito User Pool](iconos/cognito.png) Cognito User Pool | Directorio de usuarios, login y JWT | Login de usuarios, MFA/federación | Costos MAU/features, integración y UX |
| ![AWS Cognito Identity Pool](iconos/cognito.png) Cognito Identity Pool | Credenciales AWS temporales | Acceso cliente a recursos AWS si se requiere | Roles extra; no necesario para login |
| ![AWS IAM](iconos/iam.png) IAM | Identidad y permisos de AWS | Backend accede a RDS/S3/SQS según rol | No es el directorio de usuarios de negocio |
| Auth en backend | Login y sesiones propios | Control total o requisitos especiales | Seguridad, recuperación y operación |

**Decisión / idea clave:** Decisión: User Pool para login; FastAPI mantiene la autorización de negocio.

**Notas para instructor**

OIDC/OAuth y JWT no eliminan las reglas de negocio. No confundir user pool con identity pool. Mantener identidad propia puede ser razonable si ya existe y equipo opera seguridad. Una organización puede federar su IdP corporativo en Cognito, evitando directorio separado.

**Fuentes oficiales**

- https://docs.aws.amazon.com/cognito/latest/developerguide/cognito-how-to-authenticate.html
- https://docs.aws.amazon.com/IAM/latest/UserGuide/introduction.html

---

## 57 · Del login al acceso a un ticket

Autenticación verifica identidad; autorización decide qué puede hacer

**Login**
React usa flujo apropiado para SPA (authorization code con PKCE si corresponde) con Cognito.

**Token**
FastAPI comprueba firma, issuer, expiración, token_use y audiencia/client_id según tipo de token.

**Roles**
User e IT se asignan de forma controlada. Resolver/editar requiere rol permitido.

**Propiedad**
User solo consulta sus tickets. IT toma resolución según regla; verificar acceso en backend y no solo en UI.

**Decisión / idea clave:** Un JWT válido no significa que el usuario pueda leer cualquier ticket.

**Notas para instructor**

No confiar en grupos enviados arbitrariamente por frontend. Usar claves públicas JWKS y validar tokens de acceso. Vincular identificadores establemente al usuario de DB; migrar credenciales con plan y rollback. Probar 401 vs 403 y acceso a otro ticket.

**Fuentes oficiales**

- https://docs.aws.amazon.com/cognito/latest/developerguide/amazon-cognito-user-pools-using-tokens-verifying-a-jwt.html
- https://docs.aws.amazon.com/cognito/latest/developerguide/cognito-how-to-authenticate.html

---

## 58 · 18 - 08 a 09 Transicion



![18 - 08 a 09 Transicion](arquitectura/18%20-%2008%20a%2009%20Transicion.png)

**Notas para instructor**

La autenticación local se sustituye por Cognito User Pool. FastAPI sigue validando tokens y la autorización de tickets.

---

## 59 · 19 - 09 Arquitectura - Cognito



![19 - 09 Arquitectura - Cognito](arquitectura/19%20-%2009%20Arquitectura%20-%20Cognito.png)

**Notas para instructor**

Comprobar User/IT, identidad de propietario y acceso a adjuntos. Revocar/expirar tokens y probar que no se concede rol por el cliente.

---

## 60 · Práctica 05: desacoplar frontend y login

Demostrar independencia de despliegue sin perder seguridad

**Consola**
Crear bucket de frontend, distribución CloudFront/OAC y Cognito User Pool/app client.

**CLI**
Publicar assets, invalidar caché cuando aplique, inspeccionar config.

**Terraform**
Declarar buckets, distribución, políticas, user pool y app client.

**Evidencia**
Deep link SPA, 401 sin token, 403 por rol, 404 ante un ticket ajeno, adjunto privado y cambios de UI.

**Decisión / idea clave:** El login no debe autorizar acceso a recursos de otros usuarios.

**Notas para instructor**

Guías: [labs/08-frontend](../../../labs/08-frontend/) y [labs/09-cognito](../../../labs/09-cognito/). Se usa el dominio `cloudfront.net`; no hace falta dominio propio. Preparar el callback exacto y esperar la propagación de CloudFront antes de la demo. La API responde 404, no 403, ante un ticket ajeno, para no revelar que existe. La integración externa tiene su propia identidad en la etapa 10.

---
