variable "zone_id" { type = string }
variable "record_name" {
  description = "FQDN público da plataforma, ex: api.solidarytech.org"
  type        = string
}
variable "primary_endpoint" {
  description = "Hostname do LoadBalancer (ingress-nginx) da região primária"
  type        = string
}
variable "dr_endpoint" {
  description = "Hostname do LoadBalancer (ingress-nginx) da região de DR"
  type        = string
}
variable "health_check_path" {
  type    = string
  default = "/donation-health"
}
variable "ttl" {
  type    = number
  default = 30
}
