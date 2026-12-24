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

variable "owner_email" {
  description = "Cuenta dueña de los tickets que abren los sistemas externos. No tiene contraseña."
  type        = string
  default     = "monitoreo@example.com"
}
