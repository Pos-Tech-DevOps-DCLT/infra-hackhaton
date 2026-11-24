# Failover automático de DNS (Route 53): health check no ingress primário;
# se falhar, o registro SECONDARY (DR) passa a responder.
resource "aws_route53_health_check" "primary" {
  fqdn              = var.primary_endpoint
  port              = 80
  type              = "HTTP"
  resource_path     = var.health_check_path
  request_interval  = 10
  failure_threshold = 3
  tags              = { Name = "${var.record_name}-primary" }
}

resource "aws_route53_record" "primary" {
  zone_id         = var.zone_id
  name            = var.record_name
  type            = "CNAME"
  ttl             = var.ttl
  records         = [var.primary_endpoint]
  set_identifier  = "primary"
  health_check_id = aws_route53_health_check.primary.id

  failover_routing_policy { type = "PRIMARY" }
}

resource "aws_route53_record" "secondary" {
  zone_id        = var.zone_id
  name           = var.record_name
  type           = "CNAME"
  ttl            = var.ttl
  records        = [var.dr_endpoint]
  set_identifier = "secondary"

  failover_routing_policy { type = "SECONDARY" }
}
