variable "name_prefix" { type = string }
variable "monthly_limit_usd" { type = number }
variable "alert_emails" { type = list(string) }
variable "filter_by_project_tag" {
  description = "Filtra o budget pela tag Project (exige tag ativada como cost allocation tag)"
  type        = bool
  default     = false
}
variable "project_tag_value" {
  type    = string
  default = "SolidaryTech"
}
variable "anomaly_threshold_usd" {
  type    = number
  default = 10
}
