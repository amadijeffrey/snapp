# APIs this specific piece of infra (VPC + Private Services Access) needs.
# Cloud SQL, Cloud Run, Artifact Registry etc. each enable their own required
# APIs alongside their own resources when we write those, rather than
# bundling everything here speculatively.
resource "google_project_service" "compute" {
  service            = "compute.googleapis.com"
  disable_on_destroy = false
}

resource "google_project_service" "servicenetworking" {
  service            = "servicenetworking.googleapis.com"
  disable_on_destroy = false
}

resource "google_project_service" "sqladmin" {
  service            = "sqladmin.googleapis.com"
  disable_on_destroy = false
}
