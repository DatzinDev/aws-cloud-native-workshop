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
4. Hacer primero la demostración de consola; repetir con CLI y Terraform cuando el lab esté implementado.

El PDF completo y el PPTX son artefactos de presentación. Los Markdown incluyen guiones docentes, tablas, notas y fuentes. Las rutas de los iconos y diagramas son relativas. No hay fechas para poder reutilizarlo.

## Nota para Claude

La arquitectura V3 y el paquete de handoff previo son la fuente de verdad para el código. No agregar servicios de las comparativas al despliegue si no existe justificación en V3. Los labs descritos son objetivos didácticos; ajustar comandos y Terraform a la implementación real antes de publicar el repo. No prometer que el código actual ya soporta las etapas. Los diagramas fueron reutilizados intactos. El PPTX contiene texto, tablas nativas y notas editables; los diagramas V3 son imágenes.

Iconos de AWS obtenidos de la distribución diagrams 0.25.1 (no necesariamente el último paquete oficial): https://aws.amazon.com/architecture/icons/.