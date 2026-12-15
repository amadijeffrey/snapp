resource "google_project_service" "cloudbuild" {
  service            = "cloudbuild.googleapis.com"
  disable_on_destroy = false
}

# Cloud Build's default pool runs outside this VPC entirely, so it has no
# route to Cloud SQL's private IP (ipv4_enabled = false on the instance —
# see cloudsql.tf). This private pool peers into our VPC the same way Cloud
# Run's Direct VPC egress does for the 4 backends, which is what lets
# cloudbuild.yaml's migrate-* steps reach Cloud SQL directly to run
# `prisma migrate deploy`. The whole build runs in this pool now (Cloud
# Build only supports one pool per build, set via options.pool in
# cloudbuild.yaml) — outbound internet for the docker build/push steps
# still works via the existing Cloud NAT in network.tf.
resource "google_cloudbuild_worker_pool" "main" {
  name     = "postcards-pool"
  location = var.region

  worker_config {
    disk_size_gb = 100
    machine_type = "e2-standard-4"
  }

  network_config {
    peered_network          = google_compute_network.main.id
    peered_network_ip_range = "${var.cloudbuild_pool_range}/24"
  }

  # Needs the range actually reserved on the Private Services Access
  # connection first (network.tf) — the pool's own network_config can't
  # allocate from a block that connection doesn't already have.
  depends_on = [
    google_project_service.cloudbuild,
    google_service_networking_connection.private_vpc_connection,
  ]
}

# The migrate-* steps in cloudbuild.yaml need DATABASE_URL for each of the 4
# databases — these mirror database_url_access in service_identities.tf but
# for the Cloud Build runner identity instead of each service's own runtime
# identity.
resource "google_secret_manager_secret_iam_member" "cloudbuild_database_url_access" {
  for_each = toset(["user", "post", "timeline", "search"])

  secret_id = google_secret_manager_secret.database_url[each.key].secret_id
  role      = "roles/secretmanager.secretAccessor"
  member    = "serviceAccount:${google_service_account.cloudbuild.email}"
}
