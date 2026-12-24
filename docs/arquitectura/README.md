# Arquitectura progresiva

Once estados del mismo sistema. Cada uno reemplaza una responsabilidad que operábamos nosotros por un servicio de AWS.

| Documento | Contenido |
|---|---|
| [Matriz de decisiones](MATRIZ-DE-DECISIONES.md) | Por etapa: qué se gana, qué se asume y qué alternativa sería válida |
| [Fuentes](FUENTES.md) | Documentación oficial de AWS que respalda cada decisión |
| [mermaid/](mermaid/) | Fuente editable de cada estado (`NN-nombre.mmd`) y de cada transición (`NN-transicion.mmd`) |
| [Láminas V3](../presentaciones/ampliadas/arquitectura/) | Los mismos estados como imágenes, usadas en las guías y las presentaciones |

Los diagramas son lógicos: muestran qué habla con qué y dónde vive cada pieza (AWS, la VPC, una instancia), no un plano exacto de subnets y rutas. Los Mermaid incluyen conexiones que las láminas simplifican.

La práctica de cada estado está en [`labs/`](../../labs/).
