terraform {
  required_version = ">= 1.10"

  required_providers {
    kind       = { source = "tehcyx/kind", version = "~> 0.7" }
    kubernetes = { source = "hashicorp/kubernetes", version = "~> 2.30" }
    random     = { source = "hashicorp/random", version = "~> 3.6" }
  }
}

variable "name" {
  type    = string
  default = "local"
}

variable "workers" {
  type    = number
  default = 2
}

variable "kubeconfig_path" {
  type    = string
  default = "./kubeconfig-local"
}

resource "kind_cluster" "this" {
  name            = var.name
  kubeconfig_path = var.kubeconfig_path
  wait_for_ready  = true

  kind_config {
    kind        = "Cluster"
    api_version = "kind.x-k8s.io/v1alpha4"

    node {
      role = "control-plane"

      extra_port_mappings {
        container_port = 80
        host_port      = 8080
      }
    }

    dynamic "node" {
      for_each = range(var.workers)
      content {
        role = "worker"
      }
    }
  }
}

provider "kubernetes" {
  host                   = kind_cluster.this.endpoint
  cluster_ca_certificate = kind_cluster.this.cluster_ca_certificate
  client_certificate     = kind_cluster.this.client_certificate
  client_key             = kind_cluster.this.client_key
}

# Local stand-ins for RDS and ElastiCache. Data is ephemeral by design.
resource "kubernetes_namespace_v1" "data" {
  metadata {
    name = "data"
  }
}

resource "random_password" "db" {
  length  = 24
  special = false
}

resource "kubernetes_secret_v1" "db" {
  metadata {
    name      = "postgres"
    namespace = kubernetes_namespace_v1.data.metadata[0].name
  }
  data = {
    POSTGRES_PASSWORD = random_password.db.result
  }
}

resource "kubernetes_deployment_v1" "postgres" {
  metadata {
    name      = "postgres"
    namespace = kubernetes_namespace_v1.data.metadata[0].name
  }
  spec {
    replicas = 1
    selector {
      match_labels = { app = "postgres" }
    }
    template {
      metadata {
        labels = { app = "postgres" }
      }
      spec {
        container {
          name  = "postgres"
          image = "postgres:16"
          port {
            container_port = 5432
          }
          env {
            name  = "POSTGRES_DB"
            value = "app"
          }
          env {
            name  = "POSTGRES_USER"
            value = "app_admin"
          }
          env_from {
            secret_ref {
              name = kubernetes_secret_v1.db.metadata[0].name
            }
          }
        }
      }
    }
  }
}

resource "kubernetes_service_v1" "postgres" {
  metadata {
    name      = "postgres"
    namespace = kubernetes_namespace_v1.data.metadata[0].name
  }
  spec {
    selector = { app = "postgres" }
    port {
      port = 5432
    }
  }
}

resource "kubernetes_deployment_v1" "redis" {
  metadata {
    name      = "redis"
    namespace = kubernetes_namespace_v1.data.metadata[0].name
  }
  spec {
    replicas = 1
    selector {
      match_labels = { app = "redis" }
    }
    template {
      metadata {
        labels = { app = "redis" }
      }
      spec {
        container {
          name    = "redis"
          image   = "redis:7"
          command = ["redis-server", "--appendonly", "yes", "--maxmemory-policy", "noeviction"]
          port {
            container_port = 6379
          }
        }
      }
    }
  }
}

resource "kubernetes_service_v1" "redis" {
  metadata {
    name      = "redis"
    namespace = kubernetes_namespace_v1.data.metadata[0].name
  }
  spec {
    selector = { app = "redis" }
    port {
      port = 6379
    }
  }
}

# Same contract as provider/aws outputs.
output "kubeconfig_command" {
  value = "kubectl --kubeconfig ${var.kubeconfig_path} get nodes"
}

output "db_host" {
  value = "postgres.data.svc.cluster.local"
}

output "redis_endpoint" {
  value = "redis.data.svc.cluster.local"
}
