# Outputs of the previous stages.
data "terraform_remote_state" "stage" {
  for_each = {
    ec2       = "01-ec2"
    data      = "02-persistencia"
    cache     = "03-cache"
    events    = "04-notificaciones"
    reminders = "05-recordatorios"
    lb        = "06-escalamiento"
  }

  backend = "local"

  config = {
    path = "${path.module}/../../${each.value}/terraform/terraform.tfstate"
  }
}

locals {
  network   = data.terraform_remote_state.stage["ec2"].outputs
  data      = data.terraform_remote_state.stage["data"].outputs
  cache     = data.terraform_remote_state.stage["cache"].outputs
  events    = data.terraform_remote_state.stage["events"].outputs
  reminders = data.terraform_remote_state.stage["reminders"].outputs
  lb        = data.terraform_remote_state.stage["lb"].outputs

  # Until stage 08 the load balancer talks to Nginx; after it, straight to FastAPI.
  entry = var.serve_frontend ? { container = "web", port = 8080 } : { container = "app", port = 8000 }
}
