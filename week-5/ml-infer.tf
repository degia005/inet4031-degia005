# ML & AI capstone inference service, hardened the same way as web.tf.
resource "kubernetes_deployment_v1" "ml_infer" {
  metadata {
    name   = "ml-infer"
    labels = { app = "ml-infer" }
  }

  spec {
    replicas = 1

    selector {
      match_labels = { app = "ml-infer" }
    }

    template {
      metadata {
        labels = { app = "ml-infer" }
      }

      spec {
        security_context {
          run_as_non_root = true
          run_as_user     = "10001"
          run_as_group    = "10001"
        }

        container {
          name              = "ml-infer"
          image             = "docker.io/library/ml-ai-infer:v1"
          image_pull_policy = "IfNotPresent"

          port {
            container_port = 5001
          }

          security_context {
            allow_privilege_escalation = false

            capabilities {
              drop = ["ALL"]
            }
          }

          resources {
            requests = {
              cpu    = "50m"
              memory = "128Mi"
            }
            limits = {
              cpu    = "500m"
              memory = "256Mi"
            }
          }

          # Runs inside the container, so the NetworkPolicy can't block it.
          readiness_probe {
            exec {
              command = ["python", "-c", "import urllib.request; urllib.request.urlopen('http://localhost:5001/health')"]
            }

            initial_delay_seconds = 5
            period_seconds        = 10
            timeout_seconds       = 5
          }
        }
      }
    }
  }
}

resource "kubernetes_service_v1" "ml_infer" {
  metadata {
    name = "ml-infer"
  }

  spec {
    selector = { app = "ml-infer" }

    port {
      port        = 9290
      target_port = 5001
    }
  }
}

# Only web pods can call the inference service.
resource "kubernetes_network_policy_v1" "ml_infer_clients" {
  metadata {
    name = "ml-infer-clients"
  }

  spec {
    pod_selector {
      match_labels = { app = "ml-infer" }
    }

    policy_types = ["Ingress"]

    ingress {
      from {
        pod_selector {
          match_labels = { app = "web" }
        }
      }

      ports {
        port     = "5001"
        protocol = "TCP"
      }
    }
  }
}
