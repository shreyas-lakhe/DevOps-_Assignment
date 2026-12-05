terraform {
  required_version = ">= 1.10"

  required_providers {
    helm = { source = "hashicorp/helm", version = "~> 2.14" }
  }
}

variable "kubeconfig_path" {
  type        = string
  description = "Kubeconfig of the target cluster (from provider/aws or provider/kind)."
}

variable "kube_context" {
  type    = string
  default = null
}

# Pin after the first successful apply; null means latest.
variable "chart_versions" {
  type    = map(string)
  default = {}
}

variable "install_argocd" {
  type        = bool
  default     = true
  description = "Set false on AWS when the managed Argo CD capability is enabled."
}

variable "alertmanager_receivers_secret" {
  type        = string
  default     = null
  description = "Secret in the monitoring namespace with keys pagerduty-routing-key and slack-webhook-url. Null disables notifications."
}

provider "helm" {
  kubernetes {
    config_path    = var.kubeconfig_path
    config_context = var.kube_context
  }
}

locals {
  charts = {
    argocd           = { repo = "https://argoproj.github.io/argo-helm", chart = "argo-cd", ns = "argocd" }
    argo-rollouts    = { repo = "https://argoproj.github.io/argo-helm", chart = "argo-rollouts", ns = "argo-rollouts" }
    keda             = { repo = "https://kedacore.github.io/charts", chart = "keda", ns = "keda" }
    external-secrets = { repo = "https://charts.external-secrets.io", chart = "external-secrets", ns = "external-secrets" }
    kyverno          = { repo = "https://kyverno.github.io/kyverno", chart = "kyverno", ns = "kyverno" }
    monitoring       = { repo = "https://prometheus-community.github.io/helm-charts", chart = "kube-prometheus-stack", ns = "monitoring" }
  }

  # ASSUMPTION: chart value names for Rollouts metrics; verify on first apply.
  chart_settings = {
    monitoring = {
      "prometheus.prometheusSpec.serviceMonitorSelectorNilUsesHelmValues" = "false"
      "prometheus.prometheusSpec.podMonitorSelectorNilUsesHelmValues"     = "false"
      "prometheus.prometheusSpec.ruleSelectorNilUsesHelmValues"           = "false"
    }
    argo-rollouts = {
      "controller.metrics.enabled"                = "true"
      "controller.metrics.serviceMonitor.enabled" = "true"
    }
  }

  receivers_dir = "/etc/alertmanager/secrets/${coalesce(var.alertmanager_receivers_secret, "unset")}"

  alertmanager_disabled = yamlencode({
    alertmanager = {
      config = {
        route     = { receiver = "null" }
        receivers = [{ name = "null" }]
      }
    }
  })

  alertmanager_routed = yamlencode({
    alertmanager = {
      alertmanagerSpec = { secrets = [var.alertmanager_receivers_secret] }
      config = {
        global = { resolve_timeout = "5m" }
        route = {
          receiver        = "null"
          group_by        = ["tenant", "alertname"]
          group_wait      = "30s"
          group_interval  = "5m"
          repeat_interval = "4h"
          routes = [
            { matchers = ["severity=\"critical\""], receiver = "pagerduty" },
            { matchers = ["severity=\"warning\""], receiver = "slack" },
          ]
        }
        # A fast burn already pages; silence the slower burn alerts of the same tenant.
        inhibit_rules = [{
          source_matchers = ["alertname=\"SLOFastBurn\""]
          target_matchers = ["alertname=~\"SLOSlowBurn|SLOBudgetLeak\""]
          equal           = ["tenant"]
        }]
        receivers = [
          { name = "null" },
          { name = "pagerduty", pagerduty_configs = [{ routing_key_file = "${local.receivers_dir}/pagerduty-routing-key", send_resolved = true }] },
          { name = "slack", slack_configs = [{ api_url_file = "${local.receivers_dir}/slack-webhook-url", send_resolved = true }] },
        ]
      }
    }
  })

  chart_values = {
    monitoring = [var.alertmanager_receivers_secret == null ? local.alertmanager_disabled : local.alertmanager_routed]
  }
}

resource "helm_release" "this" {
  for_each = { for k, v in local.charts : k => v if k != "argocd" || var.install_argocd }

  name             = each.key
  repository       = each.value.repo
  chart            = each.value.chart
  namespace        = each.value.ns
  create_namespace = true
  version          = lookup(var.chart_versions, each.key, null)
  timeout          = 900
  wait             = true
  values           = lookup(local.chart_values, each.key, [])

  # Pick up PrometheusRules, PodMonitors and ServiceMonitors from any namespace.
  dynamic "set" {
    for_each = lookup(local.chart_settings, each.key, {})
    content {
      name  = set.key
      value = set.value
    }
  }
}
