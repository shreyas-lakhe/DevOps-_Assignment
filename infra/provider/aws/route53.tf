# Route 53 records for the stack: ACM validation, and the API alias to the ALB.
# The ALB is created by the cluster from the Ingress, so the alias is a second
# apply: set alb_dns_name once the Ingress has an address.
resource "aws_route53_record" "cert_validation" {
  for_each = local.dns_enabled ? {
    for o in aws_acm_certificate.api[0].domain_validation_options : o.domain_name => {
      name   = o.resource_record_name
      type   = o.resource_record_type
      record = o.resource_record_value
    }
  } : {}

  zone_id         = var.hosted_zone_id
  name            = each.value.name
  type            = each.value.type
  records         = [each.value.record]
  ttl             = 60
  allow_overwrite = true
}

data "aws_lb_hosted_zone_id" "alb" {
  count = local.dns_enabled && var.alb_dns_name != null ? 1 : 0
}

resource "aws_route53_record" "api" {
  count   = local.dns_enabled && var.alb_dns_name != null ? 1 : 0
  zone_id = var.hosted_zone_id
  name    = var.domain_name
  type    = "A"

  alias {
    name                   = var.alb_dns_name
    zone_id                = data.aws_lb_hosted_zone_id.alb[0].id
    evaluate_target_health = true
  }
}
