variable "region" {
  description = "Región de AWS del taller."
  type        = string
  default     = "us-east-1"
}

variable "name" {
  description = "Prefijo de los recursos; usa el mismo que en la etapa 01."
  type        = string
  default     = "it-tickets-tf"
}

variable "image_tag" {
  description = "Tag de las imágenes publicadas en ECR."
  type        = string
  default     = "v1"
}

variable "tasks" {
  description = "Tareas que mantiene el servicio. Con 0 se apaga sin borrar nada."
  type        = number
  default     = 2
}

variable "serve_frontend" {
  description = "La tarea incluye Nginx con el frontend. La etapa 08 lo pone en false."
  type        = bool
  default     = true
}

variable "extra_environment" {
  description = "Variables adicionales para la aplicación. La etapa 09 agrega aquí Cognito."
  type        = map(string)
  default     = {}
}
