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

variable "allowed_cidr" {
  description = "Tu IP pública con /32. Es la única que puede abrir la aplicación por HTTP."
  type        = string

  validation {
    condition     = can(cidrhost(var.allowed_cidr, 0)) && endswith(var.allowed_cidr, "/32")
    error_message = "Usa una sola IP con /32. La aplicación viaja sin cifrar hasta la etapa 08."
  }
}

variable "instances" {
  description = "Instancias que mantiene el Auto Scaling group. Con 0 se apagan todas sin borrar nada."
  type        = number
  default     = 2
}

variable "instance_type" {
  description = "Tipo de instancia x86_64."
  type        = string
  default     = "t3.small"
}

variable "repo_url" {
  description = "Repositorio que se despliega en cada instancia."
  type        = string
  default     = "https://github.com/DatzinDev/aws-cloud-native-workshop.git"
}

variable "repo_ref" {
  description = "Rama, tag o commit que ejecutan todas las instancias."
  type        = string
  default     = "master"
}
