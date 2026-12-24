# 09 · Identidad administrada

**Objetivo:** dejar de guardar contraseñas y emitir tokens. Cognito autentica; la aplicación sigue decidiendo quién ve cada ticket.

![Transición 08 → 09](../../docs/presentaciones/ampliadas/arquitectura/18%20-%2008%20a%2009%20Transicion.png)

![Estado 09](../../docs/presentaciones/ampliadas/arquitectura/19%20-%2009%20Arquitectura%20-%20Cognito.png)

## La decisión

**Problema.** FastAPI guarda hashes de contraseñas y firma sus propios tokens. Recuperación de contraseña, bloqueo por intentos, MFA, rotación de claves: todo eso sería trabajo nuestro, y los errores ahí son graves.

**Alternativas.** Mantener el login propio, si es pequeño y el equipo puede operarlo con seguridad. Federar con el proveedor de identidad de la empresa, si ya existe. No conviene montar otro servicio de identidad propio.

**Decisión.** Un user pool de Cognito con dos grupos, `User` e `IT`. El navegador inicia sesión en la página de Cognito (*Authorization Code + PKCE*) y recibe un *access token*. FastAPI valida ese token en cada petición.

| Ganamos | Asumimos |
|---|---|
| Sin contraseñas en nuestra base. | Dependencia de un proveedor y costo por usuario activo. |
| Políticas de contraseña, MFA y recuperación disponibles. | Callbacks, dominios y tokens que configurar con exactitud. |
| El mismo inicio de sesión para todas las tareas. | Vincular los usuarios existentes sin dar permisos de más. |

Tres cosas distintas que se confunden con facilidad:

| | Responde a | Quién lo hace |
|---|---|---|
| **Autenticación** | ¿Quién eres? | Cognito |
| **Autorización de negocio** | ¿Puedes ver *este* ticket? | Nuestro código (`accessible_ticket`) |
| **IAM** | ¿Puede esta tarea leer este bucket? | AWS, con el task role |

Cognito no sabe qué es un ticket. El grupo llega dentro del token, y con él la aplicación aplica **las mismas reglas de antes**: User ve lo suyo, IT ve todo.

## Antes de empezar

- [Etapa 08](../08-frontend/) funcionando en `https://<ID>.cloudfront.net`.
- Al menos un ticket creado por `user@example.com`.

## Consola

### 1. User pool

**Cognito → User pools → Create user pool**:

| Campo | Valor |
|---|---|
| Application type | **Single-page application (SPA)** |
| Name | `it-tickets` |
| Sign-in identifiers | Email |
| Self-registration | **Desactivado** |
| Required attributes | `email` |
| Return URL | `https://<ID>.cloudfront.net/`, con la barra final |

Una SPA es un cliente **público**: su código corre en el navegador y no puede guardar un secreto. Por eso no tiene *client secret* y usa PKCE.

Con el registro desactivado, solo existen las cuentas que cree un administrador. Importa para el paso 3.

Dentro del user pool:

1. **App clients → `it-tickets` → Login pages → Edit**: agrega la misma URL en **Allowed sign-out URLs** y deja los scopes `openid` y `email`.
2. **Groups**: crea `User` e `IT`, respetando las mayúsculas.
3. Anota estos valores:

| Variable | Dónde está |
|---|---|
| `COGNITO_ISSUER` | Overview → *Token signing key URL*, **sin** `/.well-known/jwks.json` |
| `COGNITO_CLIENT_ID` | App clients |
| `COGNITO_DOMAIN` | Branding → Domain, con `https://` y sin barra final |

### 2. Usuarios

Desde tu equipo. `read -s` evita que la contraseña quede en el historial; usa al menos 8 caracteres con mayúsculas, minúsculas, números y símbolos:

```bash
POOL=<USER_POOL_ID>
read -rs PASSWORD

for item in user@example.com:User it@example.com:IT; do
  email=${item%%:*}
  aws cognito-idp admin-create-user --user-pool-id "$POOL" --username "$email" \
    --user-attributes Name=email,Value="$email" Name=email_verified,Value=true \
    --message-action SUPPRESS
  aws cognito-idp admin-set-user-password --user-pool-id "$POOL" --username "$email" \
    --password "$PASSWORD" --permanent
  aws cognito-idp admin-add-user-to-group --user-pool-id "$POOL" --username "$email" \
    --group-name "${item##*:}"
done
```

### 3. Cómo se vinculan los usuarios de antes

Los tickets pertenecen a filas de la tabla `users`, creadas con el login local. Cognito identifica a cada persona con un `sub`, un identificador que no cambia. En el **primer** inicio de sesión, la aplicación:

1. Busca un usuario con ese `sub`. No existe todavía.
2. Pide a Cognito el correo y comprueba que esté **verificado**.
3. Si hay un usuario con ese correo, le asigna el `sub`: conserva sus tickets.

Desde entonces solo se usa el `sub`. Vincular por correo es seguro aquí **porque nadie puede registrarse solo**: si el registro estuviera abierto, cualquiera que verificara un correo ajeno heredaría sus tickets. Un vínculo descuidado es una escalada de privilegios.

Si un usuario pertenece a los dos grupos, la aplicación lo trata como IT. Si no pertenece a ninguno, responde 403.

### 4. Activar Cognito en la aplicación

**ECS → Task definitions → `it-tickets` → Create new revision**. Agrega al contenedor `app`:

| Variable | Valor |
|---|---|
| `COGNITO_ISSUER`, `COGNITO_CLIENT_ID`, `COGNITO_DOMAIN` | Los valores del paso 1 |

Actualiza el servicio a la nueva revisión. Con `COGNITO_ISSUER` definido, la aplicación **desactiva el login local**: `/api/login` responde 404 y los tokens anteriores dejan de valer. No quedan dos puertas abiertas.

### 5. Prueba

Abre `https://<ID>.cloudfront.net` y pulsa **Iniciar sesión con Cognito**:

1. Entra como `user@example.com`: los tickets de las etapas anteriores siguen ahí.
2. Crea un ticket con adjunto. Sal, entra como `it@example.com` y resuélvelo.
3. Sal y comprueba que vuelves a la página de inicio de sesión.

`probar.sh` ya no aplica: usaba el login local.

La interfaz oculta botones según el rol, pero eso no es seguridad. Compruébalo contra la API, con las herramientas del navegador abiertas en **Network**: copia el valor de `Authorization` de una petición de `user@example.com` a una variable, sin mostrarlo en pantalla compartida.

```bash
read -rs TOKEN      # pega solo el token, sin "Bearer "
APP=https://<ID>.cloudfront.net

curl -s -o /dev/null -w '%{http_code}\n' "$APP/api/tickets"                                    # 401: sin token
curl -s -o /dev/null -w '%{http_code}\n' "$APP/api/tickets" -H "Authorization: Bearer ${TOKEN}x" # 401: firma alterada
curl -s -o /dev/null -w '%{http_code}\n' -X PATCH "$APP/api/tickets/1" -H "Authorization: Bearer $TOKEN" \
  -H 'Content-Type: application/json' -d '{"status":"resolved","priority":"high"}'              # 403: User no resuelve
```

Mira qué afirma el token, sin verificar la firma:

```bash
cut -d. -f2 <<<"$TOKEN" | tr '_-' '/+' | base64 -d 2>/dev/null; echo
```

Verás `sub`, `cognito:groups`, `token_use: access`, `client_id`, `iss` y `exp`. La API comprueba la firma con las claves públicas de Cognito, el emisor, la caducidad, que sea un *access token* y que sea de este cliente. Un *ID token* no abre la API: sirve para que el frontend sepa quién eres, no para autorizar.

## AWS CLI

```bash
aws cognito-idp list-users --user-pool-id "$POOL" \
  --query 'Users[].{Usuario:Username,Estado:UserStatus,Activo:Enabled}' --output table

aws cognito-idp admin-list-groups-for-user --user-pool-id "$POOL" --username user@example.com \
  --query 'Groups[].GroupName'
```

Quita a `user@example.com` del grupo `User`, espera a que caduque su token o vuelve a iniciar sesión, y la API responderá 403. Vuelve a agregarlo.

## Terraform

[`terraform/`](terraform/) crea el user pool, los grupos, el dominio y el cliente, con la dirección de CloudFront como callback:

```bash
cd labs/09-cognito/terraform
terraform init
terraform apply
terraform output -json stage07_tfvars > ../../07-ecs-fargate/terraform/etapa09.auto.tfvars.json

cd ../../07-ecs-fargate/terraform
terraform apply
```

El segundo `apply` publica una revisión con las tres variables. Crea los usuarios del paso 2 con `terraform -chdir=../../09-cognito/terraform output -raw user_pool_id`.

Los usuarios de prueba no están en el código: su contraseña quedaría guardada en el estado.

## Comprobación

- [ ] User e IT inician sesión con Cognito y conservan sus permisos.
- [ ] Los tickets anteriores siguen visibles para su dueño.
- [ ] La API rechaza: sin token, token alterado y User intentando resolver.
- [ ] `/api/login` responde 404.
- [ ] Sabes explicar la diferencia entre Cognito, IAM y `accessible_ticket`.

## Volver atrás

Publica una revisión sin las tres variables `COGNITO_*`: vuelve el login local, con las contraseñas que cada usuario tenía. El vínculo (`cognito_sub`) queda guardado y sirve si activas Cognito otra vez. Los usuarios creados solo en Cognito no tienen contraseña local y no podrán entrar. Nunca dejes los dos métodos activos a la vez: el más débil sería la puerta de entrada.

## Costo y limpieza

Cognito cobra por usuario activo al mes y por funciones avanzadas; con dos usuarios de prueba, nada apreciable. Revisa el [precio vigente](https://aws.amazon.com/cognito/pricing/) antes de usarlo con usuarios reales.

Para eliminar la etapa: el dominio del user pool y después el user pool.

## Problemas frecuentes

| Síntoma | Causa y solución |
|---|---|
| `redirect_mismatch` | La Return URL debe coincidir exactamente, incluida la barra final. |
| Página de login no disponible | Asigna un estilo al cliente en **Branding → Managed login**. |
| `Tu usuario no pertenece al grupo User ni IT` | Agrégalo al grupo y vuelve a iniciar sesión: los grupos van dentro del token. |
| `Cognito no devolvió un correo verificado` | Falta el scope `email` o el atributo `email_verified`. |
| `No se pudo contactar con Cognito` | La tarea no puede salir a internet: revisa la IP pública y su security group. |
| Tras iniciar sesión, vuelve al botón | `COGNITO_CLIENT_ID` o `COGNITO_ISSUER` no corresponden a este user pool. |

**Referencias:** [Verificar tokens](https://docs.aws.amazon.com/cognito/latest/developerguide/amazon-cognito-user-pools-using-tokens-verifying-a-jwt.html) · [PKCE en Cognito](https://docs.aws.amazon.com/cognito/latest/developerguide/using-pkce-in-authorization-code.html) · [Grupos](https://docs.aws.amazon.com/cognito/latest/developerguide/cognito-user-pools-user-groups.html)

**Siguiente:** [10 · Integraciones externas](../10-integracion/).
