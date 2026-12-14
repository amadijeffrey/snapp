resource "google_project_service" "run" {
  service            = "run.googleapis.com"
  disable_on_destroy = false
}

locals {
  image_repo = "${var.region}-docker.pkg.dev/${var.project_id}/snapp"

  # Pinned to the last successful build (commit 2454db0) just so these
  # resources have a valid image to be created with. After this, image
  # updates happen via cloudbuild.yaml's deploy steps, not by editing this
  # value and re-applying — see the lifecycle.ignore_changes on each
  # resource below.
  image_tag = "2454db0"
}

# INGRESS_TRAFFIC_ALL only controls where a request is allowed to come from
# (public internet vs. VPC-internal) — Cloud Run's IAM layer separately
# blocks every caller by default regardless of ingress, unless explicitly
# granted. This makes the 4 APIs actually publicly reachable, matching how
# they already behave locally (no Cloud-Run-level auth gate; each service's
# own JWT middleware is what's meant to guard specific routes, not this).
# Worker pools don't need this — they have no invoker/HTTP concept at all.
resource "google_cloud_run_v2_service_iam_member" "public_invoke" {
  for_each = {
    user     = google_cloud_run_v2_service.user_service.name
    post     = google_cloud_run_v2_service.post_service.name
    timeline = google_cloud_run_v2_service.timeline_service.name
    search   = google_cloud_run_v2_service.search_service.name
  }

  location = var.region
  name     = each.value
  role     = "roles/run.invoker"
  member   = "allUsers"
}

# ---------------------------------------------------------------------------
# user-service — API only, no worker.
# ---------------------------------------------------------------------------
resource "google_cloud_run_v2_service" "user_service" {
  name     = "user-service"
  location = var.region
  ingress  = "INGRESS_TRAFFIC_ALL"

  template {
    service_account = google_service_account.user_service.email

    vpc_access {
      network_interfaces {
        subnetwork = google_compute_subnetwork.main.id
      }
      # Only RabbitMQ/Cloud SQL traffic needs the VPC — calls to Secret
      # Manager etc. stay on Google's normal path instead of routing
      # through our NAT unnecessarily.
      egress = "PRIVATE_RANGES_ONLY"
    }

    containers {
      image = "${local.image_repo}/user-service:${local.image_tag}"

      env {
        name = "DATABASE_URL"
        value_source {
          secret_key_ref {
            secret  = google_secret_manager_secret.database_url["user"].secret_id
            version = "latest"
          }
        }
      }
      env {
        name = "RABBITMQ_URL"
        value_source {
          secret_key_ref {
            secret  = google_secret_manager_secret.rabbitmq_url.secret_id
            version = "latest"
          }
        }
      }
      env {
        name = "JWT_SECRET"
        value_source {
          secret_key_ref {
            secret  = google_secret_manager_secret.jwt_secret.secret_id
            version = "latest"
          }
        }
      }
      env {
        name  = "RABBITMQ_EXCHANGE"
        value = "postcards.events"
      }
    }
  }

  lifecycle {
    ignore_changes = [template[0].containers[0].image]
  }

  depends_on = [google_project_service.run]
}

# ---------------------------------------------------------------------------
# post-service — API + 2 workers (processWorker, finalizeWorker).
# ---------------------------------------------------------------------------
resource "google_cloud_run_v2_service" "post_service" {
  name     = "post-service"
  location = var.region
  ingress  = "INGRESS_TRAFFIC_ALL"

  template {
    service_account = google_service_account.post_service.email

    vpc_access {
      network_interfaces {
        subnetwork = google_compute_subnetwork.main.id
      }
      egress = "PRIVATE_RANGES_ONLY"
    }

    containers {
      image = "${local.image_repo}/post-service:${local.image_tag}"

      env {
        name = "DATABASE_URL"
        value_source {
          secret_key_ref {
            secret  = google_secret_manager_secret.database_url["post"].secret_id
            version = "latest"
          }
        }
      }
      env {
        name = "RABBITMQ_URL"
        value_source {
          secret_key_ref {
            secret  = google_secret_manager_secret.rabbitmq_url.secret_id
            version = "latest"
          }
        }
      }
      env {
        name = "JWT_SECRET"
        value_source {
          secret_key_ref {
            secret  = google_secret_manager_secret.jwt_secret.secret_id
            version = "latest"
          }
        }
      }
      env {
        name  = "RABBITMQ_EXCHANGE"
        value = "postcards.events"
      }
      # Only the API's /presign handler needs these — GCS access itself is
      # via the attached service account (post_service), not a key file.
      env {
        name  = "GCS_BUCKET"
        value = google_storage_bucket.uploads.name
      }
      env {
        name  = "GCS_UPLOAD_PREFIX"
        value = "uploads"
      }
      env {
        name  = "GCS_SIGNED_URL_EXPIRY_MINUTES"
        value = "15"
      }
    }
  }

  lifecycle {
    ignore_changes = [template[0].containers[0].image]
  }

  depends_on = [google_project_service.run]
}

resource "google_cloud_run_v2_worker_pool" "post_process_worker" {
  name     = "post-process-worker"
  location = var.region

  template {
    service_account = google_service_account.post_service.email

    vpc_access {
      network_interfaces {
        subnetwork = google_compute_subnetwork.main.id
      }
      egress = "PRIVATE_RANGES_ONLY"
    }

    containers {
      image   = "${local.image_repo}/post-service:${local.image_tag}"
      command = ["node", "src/workers/processWorker.js"]

      env {
        name = "DATABASE_URL"
        value_source {
          secret_key_ref {
            secret  = google_secret_manager_secret.database_url["post"].secret_id
            version = "latest"
          }
        }
      }
      env {
        name = "RABBITMQ_URL"
        value_source {
          secret_key_ref {
            secret  = google_secret_manager_secret.rabbitmq_url.secret_id
            version = "latest"
          }
        }
      }
      env {
        name  = "RABBITMQ_EXCHANGE"
        value = "postcards.events"
      }
      env {
        name  = "GCS_BUCKET"
        value = google_storage_bucket.uploads.name
      }
      env {
        name  = "GCS_UPLOAD_PREFIX"
        value = "uploads"
      }
      env {
        name  = "GCS_FINAL_PREFIX"
        value = "posts"
      }
      env {
        name  = "GCS_PUBSUB_SUBSCRIPTION"
        value = google_pubsub_subscription.uploads.name
      }
    }
  }

  scaling {
    scaling_mode          = "MANUAL"
    manual_instance_count = 1
  }

  lifecycle {
    ignore_changes = [template[0].containers[0].image]
  }

  depends_on = [google_project_service.run]
}

resource "google_cloud_run_v2_worker_pool" "post_finalize_worker" {
  name     = "post-finalize-worker"
  location = var.region

  template {
    service_account = google_service_account.post_service.email

    vpc_access {
      network_interfaces {
        subnetwork = google_compute_subnetwork.main.id
      }
      egress = "PRIVATE_RANGES_ONLY"
    }

    containers {
      image   = "${local.image_repo}/post-service:${local.image_tag}"
      command = ["node", "src/workers/finalizeWorker.js"]

      env {
        name = "DATABASE_URL"
        value_source {
          secret_key_ref {
            secret  = google_secret_manager_secret.database_url["post"].secret_id
            version = "latest"
          }
        }
      }
      env {
        name = "RABBITMQ_URL"
        value_source {
          secret_key_ref {
            secret  = google_secret_manager_secret.rabbitmq_url.secret_id
            version = "latest"
          }
        }
      }
      env {
        name  = "RABBITMQ_EXCHANGE"
        value = "postcards.events"
      }
      # Only needs the bucket name — finalizeWorker receives finalObjectPath
      # directly from the event payload, it doesn't compute paths itself.
      env {
        name  = "GCS_BUCKET"
        value = google_storage_bucket.uploads.name
      }
    }
  }

  scaling {
    scaling_mode          = "MANUAL"
    manual_instance_count = 1
  }

  lifecycle {
    ignore_changes = [template[0].containers[0].image]
  }

  depends_on = [google_project_service.run]
}

# ---------------------------------------------------------------------------
# timeline-service — API + 1 worker.
# ---------------------------------------------------------------------------
resource "google_cloud_run_v2_service" "timeline_service" {
  name     = "timeline-service"
  location = var.region
  ingress  = "INGRESS_TRAFFIC_ALL"

  template {
    service_account = google_service_account.timeline_service.email

    vpc_access {
      network_interfaces {
        subnetwork = google_compute_subnetwork.main.id
      }
      egress = "PRIVATE_RANGES_ONLY"
    }

    containers {
      image = "${local.image_repo}/timeline-service:${local.image_tag}"

      env {
        name = "DATABASE_URL"
        value_source {
          secret_key_ref {
            secret  = google_secret_manager_secret.database_url["timeline"].secret_id
            version = "latest"
          }
        }
      }
      env {
        name = "RABBITMQ_URL"
        value_source {
          secret_key_ref {
            secret  = google_secret_manager_secret.rabbitmq_url.secret_id
            version = "latest"
          }
        }
      }
      env {
        name = "JWT_SECRET"
        value_source {
          secret_key_ref {
            secret  = google_secret_manager_secret.jwt_secret.secret_id
            version = "latest"
          }
        }
      }
      env {
        name  = "RABBITMQ_EXCHANGE"
        value = "postcards.events"
      }
    }
  }

  lifecycle {
    ignore_changes = [template[0].containers[0].image]
  }

  depends_on = [google_project_service.run]
}

resource "google_cloud_run_v2_worker_pool" "timeline_worker" {
  name     = "timeline-worker"
  location = var.region

  template {
    service_account = google_service_account.timeline_service.email

    vpc_access {
      network_interfaces {
        subnetwork = google_compute_subnetwork.main.id
      }
      egress = "PRIVATE_RANGES_ONLY"
    }

    containers {
      image   = "${local.image_repo}/timeline-service:${local.image_tag}"
      command = ["node", "src/worker.js"]

      env {
        name = "DATABASE_URL"
        value_source {
          secret_key_ref {
            secret  = google_secret_manager_secret.database_url["timeline"].secret_id
            version = "latest"
          }
        }
      }
      env {
        name = "RABBITMQ_URL"
        value_source {
          secret_key_ref {
            secret  = google_secret_manager_secret.rabbitmq_url.secret_id
            version = "latest"
          }
        }
      }
      env {
        name  = "RABBITMQ_EXCHANGE"
        value = "postcards.events"
      }
    }
  }

  scaling {
    scaling_mode          = "MANUAL"
    manual_instance_count = 1
  }

  lifecycle {
    ignore_changes = [template[0].containers[0].image]
  }

  depends_on = [google_project_service.run]
}

# ---------------------------------------------------------------------------
# search-service — API + 1 worker. No JWT_SECRET: this service never
# verifies auth tokens (confirmed — no authMiddleware usage anywhere in it).
# ---------------------------------------------------------------------------
resource "google_cloud_run_v2_service" "search_service" {
  name     = "search-service"
  location = var.region
  ingress  = "INGRESS_TRAFFIC_ALL"

  template {
    service_account = google_service_account.search_service.email

    vpc_access {
      network_interfaces {
        subnetwork = google_compute_subnetwork.main.id
      }
      egress = "PRIVATE_RANGES_ONLY"
    }

    containers {
      image = "${local.image_repo}/search-service:${local.image_tag}"

      env {
        name = "DATABASE_URL"
        value_source {
          secret_key_ref {
            secret  = google_secret_manager_secret.database_url["search"].secret_id
            version = "latest"
          }
        }
      }
      env {
        name = "RABBITMQ_URL"
        value_source {
          secret_key_ref {
            secret  = google_secret_manager_secret.rabbitmq_url.secret_id
            version = "latest"
          }
        }
      }
      env {
        name  = "RABBITMQ_EXCHANGE"
        value = "postcards.events"
      }
    }
  }

  lifecycle {
    ignore_changes = [template[0].containers[0].image]
  }

  depends_on = [google_project_service.run]
}

resource "google_cloud_run_v2_worker_pool" "search_worker" {
  name     = "search-worker"
  location = var.region

  template {
    service_account = google_service_account.search_service.email

    vpc_access {
      network_interfaces {
        subnetwork = google_compute_subnetwork.main.id
      }
      egress = "PRIVATE_RANGES_ONLY"
    }

    containers {
      image   = "${local.image_repo}/search-service:${local.image_tag}"
      command = ["node", "src/worker.js"]

      env {
        name = "DATABASE_URL"
        value_source {
          secret_key_ref {
            secret  = google_secret_manager_secret.database_url["search"].secret_id
            version = "latest"
          }
        }
      }
      env {
        name = "RABBITMQ_URL"
        value_source {
          secret_key_ref {
            secret  = google_secret_manager_secret.rabbitmq_url.secret_id
            version = "latest"
          }
        }
      }
      env {
        name  = "RABBITMQ_EXCHANGE"
        value = "postcards.events"
      }
    }
  }

  scaling {
    scaling_mode          = "MANUAL"
    manual_instance_count = 1
  }

  lifecycle {
    ignore_changes = [template[0].containers[0].image]
  }

  depends_on = [google_project_service.run]
}
