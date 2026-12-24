# Persistencia y caché

Datzin · Alejandro Zárate

Bloque 2 · Separar el estado de la máquina para poder reemplazar el cómputo

Cada apartado corresponde a una diapositiva. Las láminas de V3 son el diseño objetivo del taller, no prueba de implementación.

---

## 14 · Persistencia y caché

Separar el estado de la máquina para poder reemplazar el cómputo

**Notas para instructor**

Presentar el bloque en relación con la evolución del proyecto. La duración no está fijada; adaptar la demostración y el ejercicio al grupo.

---

## 15 · Almacenamiento: objeto, bloque o archivo

El tipo de acceso importa más que el tamaño del disco

| Servicio | Qué es | Cuándo usarlo | Trade-off |
|---|---|---|---|
| ![AWS S3](iconos/s3.png) S3 | Objetos identificados por clave vía API | Adjuntos, backups, data lake, assets | No es filesystem POSIX; solicitudes y tráfico |
| ![AWS EBS](iconos/ebs.png) EBS | Bloques para una instancia | SO, DB sobre VM, discos de aplicación | Limitado a su AZ; gestionar volumen |
| ![AWS EFS](iconos/efs.png) EFS | Filesystem NFS compartido | Varias VMs/tasks leyendo archivos | Latencia de red, capacidad/throughput |
| ![AWS FSx](iconos/fsx.png) FSx | Filesystems administrados especializados | Windows, Lustre, ONTAP, OpenZFS | Costo y complejidad según elección |

**Decisión / idea clave:** Decisión: S3 para adjuntos; EBS permanece solo donde hace falta disco.

**Notas para instructor**

S3 permite versionado, lifecycle y acceso con políticas/URLs firmadas. EFS sirve cuando hace falta interfaz filesystem multi-instancia. EBS ofrece distintos tipos de volumen; Multi-Attach se limita a configuraciones compatibles. FSx es una familia de servicios.

**Fuentes oficiales**

- https://aws.amazon.com/products/storage/
- https://docs.aws.amazon.com/AmazonS3/latest/userguide/Welcome.html

---

## 16 · Bases de datos operacionales

Elegir por modelo, consultas, consistencia y patrones de acceso

| Servicio | Qué es | Cuándo usarlo | Trade-off |
|---|---|---|---|
| ![AWS RDS](iconos/rds.png) RDS | SQL relacional administrado | Migrar PostgreSQL/MySQL y consultas JOIN | Capacidad, conexiones y motor propio |
| ![AWS Aurora](iconos/aurora.png) Aurora | SQL compatible MySQL/PostgreSQL | Escala, opciones de alta disponibilidad | Costo y arquitectura propios; validar compatibilidad |
| ![AWS DynamoDB](iconos/dynamodb.png) DynamoDB | NoSQL clave-valor y documentos | Accesos previsibles por clave, escala variable | Diseñar claves/índices; sin JOIN nativo |
| ![AWS DocumentDB](iconos/documentdb.png) DocumentDB | Documentos con API compatible MongoDB | Datos semiestructurados y patrones documentales | Compatibilidad parcial; validar consultas |

**Decisión / idea clave:** Decisión: RDS PostgreSQL conserva las relaciones de tickets, usuarios y estados.

**Notas para instructor**

Aurora es parte de la familia Amazon RDS, pero tiene arquitectura de almacenamiento propia. Aurora DSQL es otra opción relacional distribuida con un conjunto SQL distinto; no confundir con Aurora PostgreSQL ni proponer migración automática. DynamoDB admite transacciones y consultas por claves/índices, pero exige otro diseño. DocumentDB no es MongoDB autogestionado.

**Fuentes oficiales**

- https://docs.aws.amazon.com/decision-guides/latest/decision-guides/databases-on-aws-how-to-choose.html
- https://aws.amazon.com/products/databases/

---

## 17 · Datos especializados y analítica

Un motor adicional solo se justifica cuando resuelve un patrón distinto

| Servicio | Qué es | Cuándo usarlo | Trade-off |
|---|---|---|---|
| ![AWS Redshift](iconos/redshift.png) Redshift | Data warehouse analítico | BI, agregaciones sobre grandes conjuntos | Carga/ETL, costo y latencia de analítica |
| ![AWS OpenSearch Service](iconos/opensearch.png) OpenSearch Service | Índices de búsqueda y análisis | Búsqueda textual, logs, vectores | Sincronización e índices; no fuente SQL |
| ![AWS Neptune](iconos/neptune.png) Neptune | Base de datos de grafos | Relaciones y recorridos complejos | Modelo/consultas de grafo, costo |
| ![AWS ElastiCache](iconos/elasticache.png) ElastiCache | Caché en memoria administrada | Acelerar lecturas y reducir carga SQL | TTL, invalidación y miss siguen en código |

**Decisión / idea clave:** Para nuestros tickets, PostgreSQL y una caché ya cubren el escenario.

**Notas para instructor**

Explicar OLTP frente a OLAP: operaciones de usuario vs análisis agregado. Para data/IA, S3 + Redshift u OpenSearch pueden ser útiles en otras aplicaciones, pero no forzar estos servicios al gestor. Una búsqueda SQL simple puede bastar antes de agregar un índice externo.

**Fuentes oficiales**

- https://docs.aws.amazon.com/decision-guides/latest/decision-guides/databases-on-aws-how-to-choose.html
- https://aws.amazon.com/products/databases/

---

## 18 · RDS: ¿qué cambia realmente?

La base de datos ya no se despliega como contenedor en el servidor

**AWS opera el motor**
Infraestructura, mantenimiento administrado, backups automáticos configurables y opciones de failover.

**Nosotros operamos los datos**
Esquema, migraciones, consultas, índices, usuarios SQL, TLS y límites de conexiones.

**Alta disponibilidad**
Multi-AZ (según configuración) mejora recuperación; réplicas de lectura, según modalidad, ayudan en consultas. No confundir ambos.

**Migración**
Crear destino privado, restaurar datos y comprobar integridad. Cambiar conexión; documentar rollback.

**Decisión / idea clave:** No pagar Multi-AZ solo por usar AWS; elegir según RTO/RPO y presupuesto.

**Notas para instructor**

Un RDS single-AZ tiene menor costo y tolerancia a fallo que una configuración multi-AZ. RTO es tiempo de recuperación objetivo y RPO cuánto dato se tolera perder. Usar Secrets Manager o mecanismos seguros y SG que permita solo la app. Conservar backups y ensayar restauración.

**Fuentes oficiales**

- https://docs.aws.amazon.com/decision-guides/latest/decision-guides/databases-on-aws-how-to-choose.html
- https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/Welcome.html

---

## 19 · S3: adjuntos fuera de la aplicación

La base guarda metadatos; el objeto se guarda en un bucket privado

**Subir**
La API autentica y autoriza el ticket. Genera clave y URL firmada de corta duración si aplica.

**Guardar**
Registrar en PostgreSQL clave, tamaño, tipo y estado del adjunto. El archivo vive en S3.

**Consultar**
Validar acceso al ticket antes de emitir enlace firmado. Evitar buckets públicos y claves predecibles sin autorización.

**Consistencia**
Una carga puede terminar sin registro SQL o al revés. Manejar estado pendiente, validación y limpieza.

**Decisión / idea clave:** El adjunto deja de depender del disco de cualquier réplica.

**Notas para instructor**

Discutir CORS, tamaño máximo, MIME, checksum y expiración. Un enlace prefirmado es una credencial temporal; no compartirlo innecesariamente. No meter credenciales AWS en el frontend. La demo puede subir por backend de forma sencilla, según implementación.

**Fuentes oficiales**

- https://aws.amazon.com/products/storage/
- https://docs.aws.amazon.com/AmazonS3/latest/userguide/ShareObjectPreSignedURL.html

---

## 20 · 04 - 01 a 02 Transicion



![04 - 01 a 02 Transicion](arquitectura/04%20-%2001%20a%2002%20Transicion.png)

**Notas para instructor**

Se elimina Postgres local y el volumen de adjuntos como componentes de producción. RDS privado se ubica fuera de EC2; S3 es un servicio regional fuera de la VPC, accesible con permisos y conectividad apropiados.

---

## 21 · 05 - 02 Arquitectura - Persistencia



![05 - 02 Arquitectura - Persistencia](arquitectura/05%20-%2002%20Arquitectura%20-%20Persistencia.png)

**Notas para instructor**

Comprobar que la aplicación sigue funcionando tras recrear/reiniciar la VM. Revisar que adjuntos y SQL sobreviven.

---

## 22 · ¿Cuándo vale la pena una caché?

Una caché evita consultar el origen en todas las lecturas, pero puede devolver datos desactualizados

**Cache-aside: hit**
API consulta Redis/Valkey por clave. Si existe, responde sin consultar Postgres.

**Cache-aside: miss**
Consultar RDS, escribir resultado en caché con TTL y devolver.

**Cambios**
Actualizar la fuente de verdad e invalidar la clave. TTL limita antigüedad, no garantiza consistencia inmediata.

**Medir**
Hit rate, latencia, carga SQL, evicciones y costo. Si no mejora, eliminarla.

**Decisión / idea clave:** No confiar la autorización ni el estado definitivo del ticket a una caché.

**Notas para instructor**

Ejemplo: listar tickets de IT, medir con y sin caché. Las claves deben considerar el alcance del usuario/rol para evitar fugas. Si la dependencia falla, diseñar fallback a DB y controlar la avalancha de queries.

**Fuentes oficiales**

- https://docs.aws.amazon.com/AmazonElastiCache/latest/dg/related-services-choose-between-memorydb-and-redis.html

---

## 23 · Caché: decisiones de operación

La misma API de Redis/Valkey puede tener infra y costos distintos

| Servicio | Qué es | Cuándo usarlo | Trade-off |
|---|---|---|---|
| ![AWS ElastiCache por nodo](iconos/elasticache.png) ElastiCache por nodo | Capacidad de caché provisionada | Tráfico estable y control del tamaño | Planeación, pago por nodo, escalado |
| ![AWS ElastiCache serverless](iconos/elasticache.png) ElastiCache serverless | Capacidad gestionada según demanda | Tráfico variable, menor planeación | Precio por uso y requisitos de servicio |
| ![AWS Redis/Valkey en EC2](iconos/ec2.png) Redis/Valkey en EC2 | Motor y hosts autogestionados | Control de versión y uso bajo | Parcheo, failover y monitoreo propios |

**Decisión / idea clave:** Decisión: ElastiCache compatible con el patrón existente.

**Notas para instructor**

ElastiCache ofrece Valkey, Redis OSS o Memcached según modalidad. AWS MemoryDB es una base durable en memoria para fuente de verdad de baja latencia; no es necesaria para este proyecto. Verificar motor, compatibilidad, precios y disponibilidad regional antes del lab. No afirmar que serverless siempre cuesta menos.

**Fuentes oficiales**

- https://docs.aws.amazon.com/AmazonElastiCache/latest/dg/related-services-choose-between-memorydb-and-redis.html
- https://docs.aws.amazon.com/memorydb/latest/devguide/what-is-memorydb.html

---

## 24 · 06 - 02 a 03 Transicion



![06 - 02 a 03 Transicion](arquitectura/06%20-%2002%20a%2003%20Transicion.png)

**Notas para instructor**

Retirar el contenedor Redis de producción. Configurar endpoint, seguridad, TLS y expiración según la opción seleccionada.

---

## 25 · 07 - 03 Arquitectura - Cache administrada



![07 - 03 Arquitectura - Cache administrada](arquitectura/07%20-%2003%20Arquitectura%20-%20Cache%20administrada.png)

**Notas para instructor**

La aplicación, caché y base de datos tienen distintos ciclos de vida. Si la app falla, la caché y los datos no desaparecen por ese hecho.

---

## 26 · Práctica 02: externalizar el estado

Migrar sin cambiar el comportamiento del sitio

**Consola**
Crear RDS, bucket y ElastiCache. Ver grupos de seguridad y permisos.

**CLI**
Listar instancias RDS, buckets y cachés; probar acceso con el rol de la app.

**Terraform**
Declarar SG, instancia RDS, bucket, secreto y nodo de caché, en dos capas que leen la red de la etapa 01. La contraseña no queda en el estado.

**Evidencia**
Crear ticket, adjuntar, reiniciar app, validar lectura y comparar con/sin caché.

**Decisión / idea clave:** Revisar costos por hora, capacidad y requests; limpiar el entorno de práctica.

**Notas para instructor**

Guías: [labs/02-persistencia](../../../labs/02-persistencia/) y [labs/03-cache](../../../labs/03-cache/). El Terraform usa valores efímeros y `_wo` para que la contraseña no llegue al estado. Mantener el origen como vuelta atrás hasta validar. La cabecera `X-App-Cache` de `/api/tickets` muestra miss y hit.

---
