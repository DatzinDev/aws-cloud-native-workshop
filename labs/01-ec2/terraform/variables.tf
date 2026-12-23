variable "region" {
  description = "Región de AWS del taller."
  type        = string
  default     = "us-east-1"
}

variable "name" {
  description = "Prefijo de los recursos. Es distinto del que usas en la consola."
  type        = string
  default     = "it-tickets-tf"
}

variable "ssh_cidr" {
  description = "Tu IP pública con /32, por ejemplo 203.0.113.10/32."
  type        = string

  validation {
    condition     = can(cidrhost(var.ssh_cidr, 0)) && endswith(var.ssh_cidr, "/32")
    error_message = "Usa una sola IP con /32. No abras SSH a todo internet."
  }
}

variable "public_key_path" {
  description = "Ruta de tu clave pública SSH."
  type        = string
  default     = "~/.ssh/it-tickets.pub"
}

variable "instance_type" {
  description = "Tipo de instancia x86_64."
  type        = string
  default     = "t3.small"
}

variable "repo_url" {
  description = "Repositorio que se despliega en la instancia."
  type        = string
  default     = "https://github.com/DatzinDev/aws-cloud-native-workshop.git"
}
