resource "google_project_service" "iam" {
  service            = "iam.googleapis.com"
  disable_on_destroy = false
}

# Dedicated identity for Cloud Build — separate from snapp-224 (post-service's
# runtime identity for signing GCS upload URLs). Keeps "CI/CD can push
# images" and "the app can sign upload URLs" as two different trust
# boundaries instead of one shared credential covering both — if either key
# ever leaks, the blast radius is just that one responsibility.
resource "google_service_account" "cloudbuild" {
  account_id   = "cloudbuild-runner"
  display_name = "Cloud Build - service image builds"

  depends_on = [google_project_service.iam]
}

# Minimum Google documents for a custom build service account pushing to
# Artifact Registry: write access to the registry, and (since cloudbuild.yaml
# now sets logging: CLOUD_LOGGING_ONLY) write access to Cloud Logging.
# Project-scoped rather than repo-scoped for now, since the Artifact
# Registry repo itself isn't tracked in Terraform yet (created manually) and
# its exact location/name aren't known here — worth tightening to a
# repo-level grant once that repo is brought under management.
resource "google_project_iam_member" "cloudbuild_artifact_writer" {
  project = var.project_id
  role    = "roles/artifactregistry.writer"
  member  = "serviceAccount:${google_service_account.cloudbuild.email}"
}

resource "google_project_iam_member" "cloudbuild_log_writer" {
  project = var.project_id
  role    = "roles/logging.logWriter"
  member  = "serviceAccount:${google_service_account.cloudbuild.email}"
}

# Needed for cloudbuild.yaml's deploy steps (gcloud run deploy / gcloud run
# worker-pools deploy) to actually update the 8 Cloud Run resources.
resource "google_project_iam_member" "cloudbuild_run_developer" {
  project = var.project_id
  role    = "roles/run.developer"
  member  = "serviceAccount:${google_service_account.cloudbuild.email}"
}

# Deploying a revision that runs AS another service account requires the
# deployer to be granted actAs on that specific target account — a separate
# check from run.developer. Scoped per-SA rather than project-wide.
resource "google_service_account_iam_member" "cloudbuild_act_as" {
  for_each = {
    user     = google_service_account.user_service.name
    post     = google_service_account.post_service.name
    timeline = google_service_account.timeline_service.name
    search   = google_service_account.search_service.name
    gateway  = google_service_account.api_gateway.name
  }

  service_account_id = each.value
  role                = "roles/iam.serviceAccountUser"
  member              = "serviceAccount:${google_service_account.cloudbuild.email}"
}

output "cloudbuild_service_account_email" {
  description = "Point the Cloud Build trigger's 'Service account' setting at this (Console: Cloud Build -> Triggers -> edit -> Service account)"
  value       = google_service_account.cloudbuild.email
}
