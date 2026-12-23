variable "region" {
  description = "Región de AWS del taller."
  type        = string
  default     = "us-east-1"
}

variable "name" {
  description = "Prefijo de los recursos; usa el mismo que en la sesión 1."
  type        = string
  default     = "it-tickets-tf"
}

variable "image_tag" {
  description = "Tag de la imagen publicada en ECR."
  type        = string
  default     = "lab"
}

variable "extra_environment" {
  description = "Variables adicionales para la aplicación. La sesión 4 agrega aquí la cola y el scheduler."
  type        = map(string)
  default     = {}
}
