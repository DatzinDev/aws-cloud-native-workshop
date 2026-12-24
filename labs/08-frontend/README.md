# 08 · Frontend desacoplado

**Objetivo:** servir React desde S3 y CloudFront con HTTPS, y dejar las tareas de ECS solo para la API.

![Transición 07 → 08](../../docs/presentaciones/ampliadas/arquitectura/16%20-%2007%20a%2008%20Transicion.png)

![Estado 08](../../docs/presentaciones/ampliadas/arquitectura/17%20-%2008%20Arquitectura%20-%20Frontend.png)

## La decisión

**Problema.** El frontend compilado son archivos estáticos, y aun así ocupan un contenedor Nginx en cada tarea. Cambiar un texto de la interfaz obliga a construir una imagen y redesplegar el backend. Y la aplicación sigue viajando por HTTP.

**Alternativas.** Dejar el frontend junto al backend, válido con poco tráfico y un solo ritmo de despliegue. Amplify Hosting, que hace esto mismo con menos pasos, si no interesa entender las piezas. Si la aplicación necesitara renderizar en el servidor (SSR), S3 no sirve.

**Decisión.** El resultado de `npm run build` se sube a un bucket S3 **privado**. CloudFront es la única entrada: sirve los archivos del bucket y reenvía `/api/*` al balanceador. Nginx sale de la tarea.

Lo que hacía Nginx se reparte así:

| Nginx hacía | Ahora lo hace |
|---|---|
| Servir los archivos de React | S3, a través de CloudFront |
| Devolver `index.html` para cualquier ruta de la app | Una función de CloudFront |
| Enviar `/api` a FastAPI | Un *behavior* de CloudFront hacia el balanceador |

| Ganamos | Asumimos |
|---|---|
| HTTPS para el navegador. | Dos artefactos que deben ser compatibles entre sí. |
| El frontend se publica sin tocar ECS. | Caché que invalidar al publicar. |
| Archivos servidos desde el borde de la red; las tareas solo atienden la API. | **Una caché mal configurada filtra datos privados.** |

El último punto es el que importa. `/api/*` usa la política **CachingDisabled**: si CloudFront guardara la respuesta de `/api/tickets`, el siguiente usuario vería los tickets de otro.

**Dos buckets.** El de adjuntos no cambia ni se hace público. El del frontend es otro: distinto contenido, distinto ciclo de vida y distinto lector.

## Antes de empezar

- [Etapa 07](../07-ecs-fargate/) funcionando: dos tareas sanas detrás del balanceador.
- Node.js en tu equipo, o Docker para compilar.

## Consola

### 1. Bucket y compilación

**S3 → Create bucket**: nombre único, por ejemplo `it-tickets-web-<tus-iniciales>`. Deja **Block all public access** activado. **No** actives *Static website hosting*: ese modo exige un bucket público.

```bash
cd frontend
npm ci
npm run build
aws s3 sync dist/ s3://<BUCKET_WEB>/ --delete
```

Abre un archivo del bucket por su URL de objeto: `AccessDenied`. Correcto.

### 2. CloudFront

**CloudFront → Create distribution**. Si la consola pide elegir un plan, usa pago por uso.

Origen 1, el frontend:

| Campo | Valor |
|---|---|
| Origin | El bucket `it-tickets-web-...` |
| Origin access | **Origin access control** (crea uno nuevo) |
| Viewer protocol policy | Redirect HTTP to HTTPS |
| Cache policy | **CachingOptimized** |
| Default root object | `index.html` |
| WAF | Desactivado para el laboratorio (tiene costo) |

Al crear, la consola muestra una **política de bucket** para copiar. Pégala en **S3 → el bucket → Permissions → Bucket policy**: permite leer solo a *esta* distribución.

Origen 2, la API. **Origins → Create origin**: el balanceador `it-tickets`, protocolo **HTTP only**. Después, **Behaviors → Create behavior**:

| Campo | Valor |
|---|---|
| Path pattern | `/api/*` |
| Origin | El balanceador |
| Viewer protocol policy | Redirect HTTP to HTTPS |
| Allowed HTTP methods | GET, HEAD, OPTIONS, PUT, POST, PATCH, DELETE |
| Cache policy | **CachingDisabled** |
| Origin request policy | **AllViewer** |

**AllViewer** reenvía `Authorization`, la query string y el cuerpo, incluidos los adjuntos.

### 3. Rutas de la aplicación

Una dirección como `/tickets/5` no es un archivo del bucket. **CloudFront → Functions → Create function**: `it-tickets-spa`, runtime 2.0:

```js
function handler(event) {
  var request = event.request;
  // A path without a file extension is a page of the app, not a file.
  if (!request.uri.split('/').pop().includes('.')) {
    request.uri = '/index.html';
  }
  return request;
}
```

**Publish** y asóciala al *behavior* **por defecto** (el de S3), en **Viewer request**.

No uses las *custom error pages* de CloudFront para esto: se aplican a toda la distribución y convertirían un 404 de la API en la página de inicio.

### 4. El balanceador solo atiende a CloudFront

En el security group `it-tickets-alb`, **reemplaza** la regla de tu IP: HTTP (80), origen prefix list **`com.amazonaws.global.cloudfront.origin-facing`**.

### 5. Quitar Nginx de la tarea

**ECS → Task definitions → `it-tickets` → Create new revision**: elimina el contenedor `web`.

En `it-tickets-task` y en la salida de `it-tickets-alb`, cambia el puerto de las reglas de 8080 a **8000**.

**ECS → el servicio → Update**: nueva revisión, y en **Load balancing** el contenedor `app:8000` con el target group `it-tickets-ecs`. Espera a que los targets estén `healthy`.

### 6. Prueba

Abre `https://<ID>.cloudfront.net`. La distribución tarda unos minutos en desplegarse.

```bash
export DEMO_USER_PASSWORD=<...> DEMO_IT_PASSWORD=<...>
./labs/00-monolito/probar.sh https://<ID>.cloudfront.net
```

Comprueba que la caché distingue estático de privado:

```bash
curl -sI https://<ID>.cloudfront.net/ | grep -i x-cache                  # Hit from cloudfront, a la segunda
curl -sI https://<ID>.cloudfront.net/api/health | grep -i x-cache        # Miss from cloudfront, siempre
curl -s -o /dev/null -w '%{http_code}\n' https://<ID>.cloudfront.net/api/tickets        # 401, no una página
curl -s -o /dev/null -w '%{http_code}\n' https://<ID>.cloudfront.net/una/ruta/de/la/app # 200
curl -s -o /dev/null -w '%{http_code}\n' --max-time 5 http://<DNS_DEL_ALB>/             # sin respuesta
```

**Publica un cambio de interfaz sin tocar ECS.** Edita un texto en `frontend/src/main.jsx` y:

```bash
npm run build
aws s3 sync dist/ s3://<BUCKET_WEB>/ --delete
aws cloudfront create-invalidation --distribution-id <ID_DISTRIBUCION> --paths /index.html
```

Vite pone un hash en el nombre de cada archivo JS y CSS, así que nunca quedan obsoletos en caché. Solo `index.html` conserva su nombre: es lo único que hay que invalidar.

## AWS CLI

```bash
aws cloudfront get-distribution --id <ID_DISTRIBUCION> \
  --query 'Distribution.{Estado:Status,Dominio:DomainName,Origenes:DistributionConfig.Origins.Items[].Id}'

aws s3 ls s3://<BUCKET_WEB>/ --recursive
aws s3api get-public-access-block --bucket <BUCKET_WEB>
aws cloudfront list-invalidations --distribution-id <ID_DISTRIBUCION> --query 'InvalidationList.Items[0]'
```

## Terraform

[`terraform/`](terraform/) crea el bucket, el control de acceso, la función, la distribución con sus dos orígenes y la regla del balanceador:

```bash
cd labs/08-frontend/terraform
terraform init
terraform apply

cd ../../../frontend && npm ci && npm run build
aws s3 sync dist/ "s3://$(terraform -chdir=../labs/08-frontend/terraform output -raw frontend_bucket)/" --delete
```

Después, quita Nginx de la tarea volviendo a aplicar la capa 07:

```bash
cd ../labs/07-ecs-fargate/terraform
echo 'serve_frontend = false' > etapa08.auto.tfvars
terraform apply
```

El plan publica una revisión con un solo contenedor y mueve las reglas al puerto 8000. La regla de tu IP en el balanceador sigue en la capa 06: solo tú puedes saltarte CloudFront. Para quitarla, elimínala en la consola o adapta esa capa.

## Comprobación

- [ ] La aplicación abre por HTTPS y `probar.sh` pasa contra CloudFront.
- [ ] `/api/*` nunca responde desde la caché; los archivos estáticos sí.
- [ ] Una ruta de la app devuelve la aplicación y un error de la API sigue siendo un error.
- [ ] Ninguno de los dos buckets es público.
- [ ] Publicaste un cambio de interfaz sin redesplegar ECS.
- [ ] La tarea tiene un solo contenedor.

## Volver atrás

Para deshacer un cambio de interfaz, vuelve a compilar el commit anterior, sincroniza e invalida. Si falla toda la etapa, la revisión anterior de la task definition aún incluye Nginx: vuelve a ella, restaura el puerto 8080 y la regla de tu IP. La base no interviene.

## Costo y limpieza

CloudFront y S3 cobran por peticiones y tráfico: en esta práctica, centavos o nada. Las primeras 1,000 rutas invalidadas al mes no se cobran. Nada de esta etapa cobra por hora.

Para eliminar la etapa: distribución (primero **Disable**, y esperar), función, control de acceso, objetos y bucket del frontend.

## Problemas frecuentes

| Síntoma | Causa y solución |
|---|---|
| `AccessDenied` en XML al abrir la aplicación | Falta la política del bucket, o el bucket está vacío. |
| Error 502 o 504 en `/api/*` | El origen debe ser **HTTP only** y el balanceador aceptar la prefix list en el puerto 80. |
| No se puede agregar la prefix list | Cuenta como 55 reglas. Quita antes otras reglas o pide más cuota. |
| Recargar `/tickets/5` da `AccessDenied` | La función no está asociada al *behavior* por defecto, o no se publicó. |
| El login devuelve la página de inicio en lugar de JSON | El *behavior* `/api/*` no existe o está por debajo del de defecto. |
| Sigue la interfaz anterior | Falta invalidar `/index.html`. |
| Subir un adjunto falla | El *behavior* `/api/*` no permite POST o no usa **AllViewer**. |
| Targets `unhealthy` tras quitar Nginx | El servicio debe registrar `app:8000` y los security groups permitir el 8000. |

**Límites de esta etapa.** Entre CloudFront y el balanceador el tráfico va por HTTP: cifrarlo requiere un dominio propio y un certificado de ACM. La prefix list admite cualquier distribución de CloudFront, no solo la tuya; para cerrarlo del todo se añade una cabecera secreta que el balanceador exige. No uses datos reales.

**Referencias:** [OAC para S3](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/private-content-restricting-access-to-s3.html) · [Políticas de caché administradas](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/using-managed-cache-policies.html) · [CloudFront Functions](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/cloudfront-functions.html) · [CloudFront y ALB](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/restrict-access-to-load-balancer.html)

**Siguiente:** [09 · Identidad administrada](../09-cognito/).
