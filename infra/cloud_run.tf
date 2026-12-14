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

# api-gateway is now the intended sole public entry point — it's the only
# Cloud Run service here that should end up with an unauthenticated
# (allUsers) invoker grant long-term.
resource "google_cloud_run_v2_service_iam_member" "gateway_public_invoke" {
  location = var.region
  name     = google_cloud_run_v2_service.api_gateway.name
  role     = "roles/run.invoker"
  member   = "allUsers"
}

# ---------------------------------------------------------------------------
# TEMPORARY — two-phase rollout, so the backends are never locked down before
# api-gateway is actually live:
#   Phase 1 (this apply): ADD the gateway's invoker grant below, but leave
#     backend_public_invoke_TEMPORARY in place too. Both can call the 4
#     backends at this point — nothing is locked down yet.
#   Phase 2 (a follow-up apply, after deploying api-gateway via cloudbuild.yaml
#     and confirming it end-to-end — health check, register/login, a
#     protected route, through the gateway's own public URL): DELETE the
#     backend_public_invoke_TEMPORARY resource below entirely. That's the
#     actual lockdown; everything else here already stays as its final state.
# ---------------------------------------------------------------------------
resource "google_cloud_run_v2_service_iam_member" "backend_public_invoke_TEMPORARY" {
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

# The 4 backends trust calls from the gateway's own identity instead of
# accepting unauthenticated traffic directly — INGRESS_TRAFFIC_ALL on each
# (below) only controls network reachability, not who's allowed to actually
# invoke them; this IAM grant is what does that. Each service's own JWT
# middleware is unrelated to this and still guards its own routes as before
# (api-gateway's fast-fail check + these services' own checks are defense in
# depth, not a replacement for each other — see packages/auth and
# services/api-gateway). Worker pools don't need this — they have no
# invoker/HTTP concept at all.
resource "google_cloud_run_v2_service_iam_member" "backend_invoke_from_gateway" {
  for_each = {
    user     = google_cloud_run_v2_service.user_service.name
    post     = google_cloud_run_v2_service.post_service.name
    timeline = google_cloud_run_v2_service.timeline_service.name
    search   = google_cloud_run_v2_service.search_service.name
  }

  location = var.region
  name     = each.value
  role     = "roles/run.invoker"
  member   = "serviceAccount:${google_service_account.api_gateway.email}"
}

# ---------------------------------------------------------------------------
# user-service — API only, no worker.
# ---------------------------------------------------------------------------
resource "google_cloud_run_v2_service" "user_service" {
  name     = "user-service"
  location = var.region
  ingress  = "INGRESS_TRAFFIC_ALL"

  # Matches live drift from repeated `gcloud run deploy` calls (cloudbuild.yaml
  # bypasses Terraform entirely for image updates) — GCP's API has been
  # returning this explicitly since some point, and without it in config,
  # Terraform proposes clearing it, which forces an unwanted new revision.
  scaling {
    min_instance_count = 0
  }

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

  # See the matching comment on user_service above.
  scaling {
    min_instance_count = 0
  }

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

  # See the matching comment on user_service above.
  scaling {
    min_instance_count = 0
  }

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

  # See the matching comment on user_service above.
  scaling {
    min_instance_count = 0
  }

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

# ---------------------------------------------------------------------------
# api-gateway — the sole public entry point in front of the 4 backends above.
# No VPC access needed: unlike those 4, it never talks to RabbitMQ or Cloud
# SQL directly, only to the other Cloud Run services over their normal public
# HTTPS endpoints (authorized via its own identity — see
# backend_invoke_from_gateway above).
# ---------------------------------------------------------------------------
resource "google_cloud_run_v2_service" "api_gateway" {
  name     = "api-gateway"
  location = var.region
  ingress  = "INGRESS_TRAFFIC_ALL"

  # See the matching comment on user_service above.
  scaling {
    min_instance_count = 0
  }

  template {
    service_account = google_service_account.api_gateway.email

    containers {
      # Google's quickstart placeholder, not local.image_repo/image_tag — that
      # tag was built before this service existed, so an api-gateway image
      # with that exact tag was never pushed. This just needs *a* valid image
      # to be created with; cloudbuild.yaml's deploy-api-gateway step points
      # this at the real image on every build after that, same pattern as the
      # 4 backends' lifecycle.ignore_changes above.
      image = "us-docker.pkg.dev/cloudrun/container/hello"

      env {
        name  = "USER_SERVICE_URL"
        value = google_cloud_run_v2_service.user_service.uri
      }
      env {
        name  = "POST_SERVICE_URL"
        value = google_cloud_run_v2_service.post_service.uri
      }
      env {
        name  = "TIMELINE_SERVICE_URL"
        value = google_cloud_run_v2_service.timeline_service.uri
      }
      env {
        name  = "SEARCH_SERVICE_URL"
        value = google_cloud_run_v2_service.search_service.uri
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
        name  = "CORS_ORIGIN"
        value = var.frontend_origin
      }
    }
  }

  lifecycle {
    ignore_changes = [template[0].containers[0].image]
  }

  depends_on = [google_project_service.run]
}
