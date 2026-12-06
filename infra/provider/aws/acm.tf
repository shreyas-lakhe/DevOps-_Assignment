# Optional DNS-validated certificate for the stack's ALB (in-region, so EU stacks stay in the EU).
# Enabled when both domain_name and hosted_zone_id are set; validation records are in route53.tf.
locals {
  dns_enabled = var.domain_name != null && var.hosted_zone_id != null
}

resource "aws_acm_certificate" "api" {
  count             = local.dns_enabled ? 1 : 0
  domain_name       = var.domain_name
  validation_method = "DNS"

  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_acm_certificate_validation" "api" {
  count                   = local.dns_enabled ? 1 : 0
  certificate_arn         = aws_acm_certificate.api[0].arn
  validation_record_fqdns = [for r in aws_route53_record.cert_validation : r.fqdn]
}
