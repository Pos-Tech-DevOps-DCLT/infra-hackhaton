output "policy_id" {
  description = "ID da policy de AIOps do donation-service"
  value       = newrelic_alert_policy.donation.id
}

output "workflow_id" {
  description = "ID do workflow que notifica os Issues"
  value       = newrelic_workflow.donation.id
}
