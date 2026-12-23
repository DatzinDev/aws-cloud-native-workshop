# Sesión 02 — Servicios administrados

**Alejandro Zárate · Datzin**

[Presentación en PDF](02-servicios-administrados.pdf)

Guion editable de la presentación, con el contenido y las notas del instructor. Los diagramas se describen como relaciones lógicas; la composición visual se conserva en el PDF. Los ejemplos de CLI y Terraform son material didáctico, no un laboratorio ya validado.

## 01. Servicios administrados

*Separa datos, archivos y secretos de EC2*


**Notas del instructor**

- Recupera el checkpoint de la primera sesión. El objetivo es hacer que la app sea reemplazable sin perder la información.

---

## 02. ¿Qué pasa si reemplazamos la instancia?

*La aplicación debe sobrevivir al cambio de servidor*

### Antes: en EC2

- **PostgreSQL**: El contenedor y su volumen dependen de la instancia.
- **Archivos**: Los adjuntos viven en el filesystem local.
- **Credenciales**: Las variables sensibles viven en el entorno.

### Después: AWS

- **Amazon RDS**: PostgreSQL administrado y endpoint estable.
- **Amazon S3**: Objetos durables, independientes del servidor.
- **Secrets Manager**: La app obtiene secretos mediante IAM.


> La app cambia de ubicación sin perder la base ni los adjuntos.

**Notas del instructor**

- Preguntar qué ocurriría si la instancia falla o creamos dos réplicas. No presentar RDS como backup automático de cualquier cambio: enseñar opciones de backup y configuración.

---

## 03. Arquitectura de la sesión 2

*El backend conserva la lógica y usa servicios administrados*

EC2/FastAPI → RDS PostgreSQL por red privada; EC2/FastAPI → S3 y Secrets Manager mediante APIs regionales y el rol IAM de instancia.

**Componentes:**

- **EC2 / FastAPI**: Rol IAM de instancia
- **RDS PostgreSQL**: Privado / 5432 desde SG app
- **Amazon S3**: Bucket privado
- **Secrets Manager**: Credenciales DB

**Límites del diagrama:** VPC / ACCESO DE RED DE LA APLICACIÓN

APIs AWS mediante el rol IAM

> RDS no es público. S3 no necesita un filesystem compartido.

**Notas del instructor**

- S3 y Secrets Manager son servicios regionales, fuera del límite VPC del diagrama. El EC2 público puede llamar a sus endpoints regionales con TLS.
- Subnets privadas en dos zonas para el DB subnet group; usar una instancia Single-AZ para laboratorio.

**Fuentes**

- https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/USER_VPC.WorkingWithRDSInstanceinaVPC.html

---

## 04. Amazon RDS: PostgreSQL

*AWS gestiona parte de la operación; tú sigues controlando acceso y esquema*

- **Motor — PostgreSQL**: Conservar modelos SQLAlchemy y consultas.
- **Red — DB subnet group**: Subnets de al menos dos zonas. Instancia de laboratorio Single-AZ.
- **Acceso — Security group de RDS**: TCP 5432 exclusivamente desde el security group de la aplicación.
- **Migración — Backup y restore**: Crear DB y migrar datos con pg_dump / pg_restore.

> Cambia la conexión del backend, no el modelo de datos.

**Notas del instructor**

- Mostrar endpoint, port, engine version, almacenamiento y mantenimiento. Usar TLS con RDS y no publicar la base.
- Esperar que RDS esté disponible antes de restaurar. Si no hay datos relevantes, crear datos de prueba de nuevo.

**Fuentes**

- https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/USER_CreateDBInstance.html

---

## 05. Objetos y secretos

*Cada servicio resuelve una necesidad distinta*

### Amazon S3

- **Bucket privado**: Activa Block Public Access y acceso mínimo por prefijo.
- **Objeto**: Guarda la key del adjunto en PostgreSQL.
- **Descarga**: Backend autoriza al usuario y emite una URL firmada corta.

### Secrets Manager

- **Secret**: Guarda usuario y contraseña de la base.
- **Permiso**: Rol EC2 con GetSecretValue sobre el ARN requerido.
- **Lectura**: Recupera el valor sin guardarlo en Git ni imprimirlo.


> Usa el rol del workload para evitar claves AWS dentro de la aplicación.

**Notas del instructor**

- Mostrar el bucket sin abrirlo al público. La URL firmada concede acceso temporal a un objeto; emitirla solo después de revisar ownership o rol IT.
- La rotación automática de secretos exige configuración adicional; no cubrirla aquí.

**Fuentes**

- https://docs.aws.amazon.com/AmazonS3/latest/userguide/PresignedUrlUploadObject.html
- https://docs.aws.amazon.com/secretsmanager/latest/userguide/retrieving-secrets.html

---

## 06. Laboratorio en AWS Console

*65 min de práctica guiada; inicia RDS primero mientras avanzamos en S3*

1. **RDS**: Crea PostgreSQL privado, subnet group y security group.
2. **S3**: Crea un bucket privado con un nombre único y sube un adjunto.
3. **Secrets Manager**: Crea el secreto y registra su ARN, no su valor.
4. **IAM**: Ajusta el rol EC2 a los permisos mínimos de S3 y secretos.
5. **App**: Restaura la base si hay datos y cambia configuración de almacenamiento.
6. **Prueba**: Crea ticket, carga adjunto y verifica acceso con ambos roles.

> No borrar la base anterior hasta comprobar los datos en RDS.

**Notas del instructor**

- El backend ya soporta S3 y Secrets Manager mediante variables de entorno; la base y los adjuntos se copian con `labs/02-managed-services/migrar-datos.sh`.
- Si la creación de RDS demora, continuar con IAM/S3 y regresar cuando el estado sea Available.

---

## 07. AWS CLI: inspeccionar datos y objetos

*15 min para reconocer nombres, ARNs, endpoints y keys*

```bash
aws rds describe-db-instances

aws s3 ls s3://<BUCKET>
aws s3 cp ejemplo.txt s3://<BUCKET>/demo/

aws secretsmanager describe-secret \
  --secret-id <SECRET_ARN>
```

**Qué comprobar**

- El endpoint y estado de RDS.
- Los objetos dentro del bucket de prueba.
- Metadatos del secreto sin mostrar su valor.

> Los permisos del perfil del alumno pueden ser distintos del rol EC2.

**Notas del instructor**

- Usa archivo inocuo de prueba y sustitución de placeholders. Si falta ejemplo.txt, crea un archivo de texto simple.
- Evita mostrar get-secret-value en la pantalla de una llamada grabada.

**Fuentes**

- https://docs.aws.amazon.com/cli/latest/reference/rds/describe-db-instances.html
- https://docs.aws.amazon.com/cli/latest/reference/s3/cp.html
- https://docs.aws.amazon.com/cli/latest/reference/secretsmanager/describe-secret.html

---

## 08. Terraform: servicios administrados

*20 min para leer recursos y mostrar cómo adoptar un bucket manual*

```hcl
resource "aws_s3_bucket" "attachments" {
  bucket = var.bucket_name
}

import {
  to = aws_s3_bucket.attachments
  id = var.bucket_name
}

# terraform plan
```

**Qué definimos**

- RDS: subnet group, DB y seguridad.
- S3: bucket y bloqueo de acceso público.
- Secrets Manager: metadata y permisos IAM.

> Importar un recurso existente requiere que HCL y estado coincidan.

**Notas del instructor**

- Cada alumno importa su bucket con `labs/02-managed-services/importar-bucket`. El instructor muestra ya aplicada la capa completa de `labs/02-managed-services/terraform`. Revisar que el plan no proponga cambios destructivos; usar bloques/políticas separados para seguridad.
- Evitar guardar valores sensibles como parámetros Terraform de ejemplo: el estado puede contener secretos. El HCL mostrado es solo ilustrativo.

**Fuentes**

- https://developer.hashicorp.com/terraform/language/import
- https://developer.hashicorp.com/terraform/cli/commands/plan

---

## 09. Comprobación de la sesión

### Evidencia del laboratorio

- [ ] API usa RDS y no el PostgreSQL local
- [ ] Adjunto visible en S3 privado
- [ ] User no accede a tickets ajenos
- [ ] App recupera los secretos por su rol

### Control de costos

- RDS cobra por instancia y almacenamiento; conserva solo lo necesario.
- S3, solicitudes y Secrets Manager pueden generar cargos.
- No dupliques recursos manuales con Terraform.

> Próxima sesión: mover el contenedor a ECS Fargate y delegar identidad.

**Notas del instructor**

- No borrar RDS, bucket ni secretos que requiere la sesión 3. Guardar identificadores/ARNs en notas no sensibles.
- Comprobar que los permisos y acceso al adjunto siguen funcionando luego de reiniciar el contenedor.

---
