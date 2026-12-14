resource "google_project_service" "secretmanager" {
  service            = "secretmanager.googleapis.com"
  disable_on_destroy = false
}

# One dedicated runtime identity per service (shared by its API and its
# worker(s), since they're the same codebase) — least privilege, same
# reasoning as cloudbuild-runner: if one leaks, the blast radius is just
# that service's own access, not everything.
resource "google_service_account" "user_service" {
  account_id   = "user-service"
  display_name = "user-service runtime identity"
  depends_on   = [google_project_service.iam]
}

resource "google_service_account" "post_service" {
  account_id   = "post-service"
  display_name = "post-service runtime identity"
  depends_on   = [google_project_service.iam]
}

resource "google_service_account" "timeline_service" {
  account_id   = "timeline-service"
  display_name = "timeline-service runtime identity"
  depends_on   = [google_project_service.iam]
}

resource "google_service_account" "search_service" {
  account_id   = "search-service"
  display_name = "search-service runtime identity"
  depends_on   = [google_project_service.iam]
}

# The gateway's own identity — what the 4 backends authorize as their sole
# Cloud Run invoker once public access is removed from them (see
# backend_invoke_from_gateway in cloud_run.tf).
resource "google_service_account" "api_gateway" {
  account_id   = "api-gateway"
  display_name = "api-gateway runtime identity"
  depends_on   = [google_project_service.iam]
}

# ---------------------------------------------------------------------------
# Secrets — values built directly from resources Terraform already manages
# (RabbitMQ VM + its password, Cloud SQL instance + its password), so nothing
# has to be hand-typed or copy-pasted into place.
# ---------------------------------------------------------------------------

# Shared by every service that verifies JWTs (user, post, timeline) — it's a
# single HMAC signing key, so it has to be the same value everywhere, not
# one per service.
resource "random_password" "jwt_secret" {
  length = 48
}

resource "google_secret_manager_secret" "jwt_secret" {
  secret_id = "jwt-secret"
  replication {
    auto {}
  }
  depends_on = [google_project_service.secretmanager]
}

resource "google_secret_manager_secret_version" "jwt_secret" {
  secret      = google_secret_manager_secret.jwt_secret.id
  secret_data = random_password.jwt_secret.result
}

# Shared by all four services/workers — same broker, same credentials,
# nothing service-specific in this one.
resource "google_secret_manager_secret" "rabbitmq_url" {
  secret_id = "rabbitmq-url"
  replication {
    auto {}
  }
  depends_on = [google_project_service.secretmanager]
}

resource "google_secret_manager_secret_version" "rabbitmq_url" {
  secret      = google_secret_manager_secret.rabbitmq_url.id
  secret_data = "amqp://postcards:${random_password.rabbitmq.result}@${google_compute_instance.rabbitmq.network_interface[0].network_ip}:5672"
}

# One per service — same host/user/password, different database name, so
# these can't be collapsed into one shared secret the way rabbitmq-url could.
resource "google_secret_manager_secret" "database_url" {
  for_each = toset(["user", "post", "timeline", "search"])

  secret_id = "database-url-${each.key}"
  replication {
    auto {}
  }
  depends_on = [google_project_service.secretmanager]
}

resource "google_secret_manager_secret_version" "database_url" {
  for_each = toset(["user", "post", "timeline", "search"])

  secret      = google_secret_manager_secret.database_url[each.key].id
  secret_data = "postgresql://postcards:${random_password.cloudsql.result}@${google_sql_database_instance.main.private_ip_address}:5432/${each.key}_db"
}

# ---------------------------------------------------------------------------
# IAM — scoped per-secret to whichever service accounts actually need it,
# instead of a blanket secretAccessor grant.
# ---------------------------------------------------------------------------

resource "google_secret_manager_secret_iam_member" "jwt_secret_access" {
  for_each = {
    user     = google_service_account.user_service.email
    post     = google_service_account.post_service.email
    timeline = google_service_account.timeline_service.email
    gateway  = google_service_account.api_gateway.email
  }

  secret_id = google_secret_manager_secret.jwt_secret.secret_id
  role      = "roles/secretmanager.secretAccessor"
  member    = "serviceAccount:${each.value}"
}

resource "google_secret_manager_secret_iam_member" "rabbitmq_url_access" {
  for_each = {
    user     = google_service_account.user_service.email
    post     = google_service_account.post_service.email
    timeline = google_service_account.timeline_service.email
    search   = google_service_account.search_service.email
  }

  secret_id = google_secret_manager_secret.rabbitmq_url.secret_id
  role      = "roles/secretmanager.secretAccessor"
  member    = "serviceAccount:${each.value}"
}

resource "google_secret_manager_secret_iam_member" "database_url_access" {
  for_each = {
    user     = google_service_account.user_service.email
    post     = google_service_account.post_service.email
    timeline = google_service_account.timeline_service.email
    search   = google_service_account.search_service.email
  }

  secret_id = google_secret_manager_secret.database_url[each.key].secret_id
  role      = "roles/secretmanager.secretAccessor"
  member    = "serviceAccount:${each.value}"
}

# ---------------------------------------------------------------------------
# post-service-specific access: GCS (replaces the local snapp.json key file),
# Pub/Sub subscriber (for processWorker).
# ---------------------------------------------------------------------------

# Read/write on just this bucket, not project-wide storage access.
resource "google_storage_bucket_iam_member" "post_service_gcs" {
  bucket = google_storage_bucket.uploads.name
  role   = "roles/storage.objectAdmin"
  member = "serviceAccount:${google_service_account.post_service.email}"
}

# Lets post-service's own identity sign GCS URLs via IAM's signBlob API
# instead of a downloaded key file — a service account can self-sign only if
# granted this role on itself.
resource "google_service_account_iam_member" "post_service_self_sign" {
  service_account_id = google_service_account.post_service.name
  role                = "roles/iam.serviceAccountTokenCreator"
  member              = "serviceAccount:${google_service_account.post_service.email}"
}

# What processWorker.js actually pulls from.
resource "google_pubsub_subscription_iam_member" "post_service_pubsub" {
  subscription = google_pubsub_subscription.uploads.name
  role         = "roles/pubsub.subscriber"
  member       = "serviceAccount:${google_service_account.post_service.email}"
}
