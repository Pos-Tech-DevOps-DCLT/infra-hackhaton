variable "name_prefix" { type = string }
variable "queue_name" {
  type    = string
  default = "donations"
}
variable "visibility_timeout" {
  type    = number
  default = 30
}
variable "message_retention_seconds" {
  type    = number
  default = 345600
}
variable "max_receive_count" {
  type    = number
  default = 3
}
variable "alarm_actions" {
  description = "ARNs (ex: SNS) notificados quando houver mensagens na DLQ"
  type        = list(string)
  default     = []
}
