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

variable "notify_email" {
  description = "Tu correo. En el laboratorio es remitente y destinatario; AWS te enviará un enlace para verificarlo."
  type        = string
}

variable "ticket_due_minutes" {
  description = "Minutos hasta el vencimiento de un ticket. Bajo, para ver el recordatorio en clase."
  type        = number
  default     = 5
}
