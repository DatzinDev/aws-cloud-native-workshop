# Presentaciones ampliadas — De Linux a Cloud Native con AWS

Seis bloques temáticos, no seis sesiones obligatorias. La progresión V3 permanece sin modificaciones. Las 21 imágenes aprobadas se intercalan con fundamentos, alternativas y decisiones.

## Presentación completa

- [PDF completo (70 diapositivas)](curso-completo.pdf)
- [PowerPoint editable](curso-completo.pptx)

## Bloques

- **01-fundamentos-y-ec2** — diapositivas 1–13. [PDF](01-fundamentos-y-ec2.pdf) · [Markdown](01-fundamentos-y-ec2.md).
- **02-persistencia-y-cache** — diapositivas 14–26. [PDF](02-persistencia-y-cache.pdf) · [Markdown](02-persistencia-y-cache.md).
- **03-eventos-y-asincronia** — diapositivas 27–38. [PDF](03-eventos-y-asincronia.pdf) · [Markdown](03-eventos-y-asincronia.md).
- **04-computo-y-escalamiento** — diapositivas 39–50. [PDF](04-computo-y-escalamiento.pdf) · [Markdown](04-computo-y-escalamiento.md).
- **05-frontend-e-identidad** — diapositivas 51–60. [PDF](05-frontend-e-identidad.pdf) · [Markdown](05-frontend-e-identidad.md).
- **06-integraciones-y-operacion** — diapositivas 61–70. [PDF](06-integraciones-y-operacion.pdf) · [Markdown](06-integraciones-y-operacion.md).

## Cómo utilizar este material

1. Explicar qué problema existe antes de enseñar el servicio.
2. Comparar las alternativas de la tabla con el grupo. Preguntar por control, costo, fallo, latencia y esfuerzo operativo.
3. Presentar la transición V3 y validar la nueva arquitectura.
4. Hacer primero la demostración de consola; repetir con CLI y Terraform siguiendo la guía de cada etapa en [`labs/`](../../../labs/).

El PDF completo y el PPTX son artefactos de presentación. Los Markdown incluyen guiones docentes, tablas, notas y fuentes. Las rutas de los iconos y diagramas son relativas. No hay fechas para poder reutilizarlo.

## Bloques y prácticas

| Bloque | Etapas | Guías |
|---|---|---|
| 01 · Fundamentos y EC2 | 00, 01 | [00-monolito](../../../labs/00-monolito/) · [01-ec2](../../../labs/01-ec2/) |
| 02 · Persistencia y caché | 02, 03 | [02-persistencia](../../../labs/02-persistencia/) · [03-cache](../../../labs/03-cache/) |
| 03 · Eventos y asincronía | 04, 05 | [04-notificaciones](../../../labs/04-notificaciones/) · [05-recordatorios](../../../labs/05-recordatorios/) |
| 04 · Cómputo y escalamiento | 06, 07 | [06-escalamiento](../../../labs/06-escalamiento/) · [07-ecs-fargate](../../../labs/07-ecs-fargate/) |
| 05 · Frontend e identidad | 08, 09 | [08-frontend](../../../labs/08-frontend/) · [09-cognito](../../../labs/09-cognito/) |
| 06 · Integraciones y operación | 10 | [10-integracion](../../../labs/10-integracion/) |

## Estado del material

Las guías y el Terraform de `labs/` implementan la progresión V3 y están ensayados en un emulador, no todavía en una cuenta real de AWS. Las diapositivas de práctica de los Markdown se ajustaron a esas guías; **el PDF y el PPTX se exportaron antes** y conservan el texto anterior en las diapositivas 8, 13, 26, 38, 50 y 60.

Los servicios de las tablas comparativas que no están en la V3 no forman parte del despliegue. Los diagramas V3 se reutilizan intactos. El PPTX contiene texto, tablas nativas y notas editables; los diagramas son imágenes.

Iconos de AWS obtenidos de la distribución diagrams 0.25.1 (no necesariamente el último paquete oficial): https://aws.amazon.com/architecture/icons/.