data "google_project" "current" {}

resource "google_project_service" "pubsub" {
  service            = "pubsub.googleapis.com"
  disable_on_destroy = false
}

# post-service's GCS_BUCKET — where /presign's signed upload URL points, and
# where processWorker downloads/uploads the original and final images.
# Pre-existing (created via Console); imported rather than recreated.
resource "google_storage_bucket" "uploads" {
  name                        = "snappshotz"
  location                    = "EUROPE-CENTRAL2"
  uniform_bucket_level_access = true

  # Already set on the real bucket (pre-existing) — without declaring it
  # here, Terraform would strip it on apply. This is almost certainly what
  # lets a browser upload directly to the signed PUT URL from /presign; curl
  # doesn't care about CORS, so it stayed invisible in all our manual tests.
  cors {
    origin          = ["*"]
    method          = ["PUT"]
    response_header = ["Content-Type"]
    max_age_seconds = 3600
  }

  depends_on = [google_project_service.pubsub]
}

# Topic GCS publishes OBJECT_FINALIZE notifications to. processWorker never
# talks to this directly — only to the subscription below. Pre-existing;
# imported.
resource "google_pubsub_topic" "uploads" {
  name = "snapp"

  depends_on = [google_project_service.pubsub]
}

# What processWorker.js actually pulls from (GCS_PUBSUB_SUBSCRIPTION).
# Pre-existing; imported. The dead_letter_policy is new — nothing like it
# existed before this.
resource "google_pubsub_subscription" "uploads" {
  name  = "snapp-sub"
  topic = google_pubsub_topic.uploads.id

  dead_letter_policy {
    dead_letter_topic     = google_pubsub_topic.uploads_dlq.id
    max_delivery_attempts = 5
  }
}

# Where a message lands after failing 5 delivery attempts to processWorker —
# e.g. a corrupt image that always crashes runPipeline(), or a bug. Without
# this, that message would just redeliver forever instead of ever landing
# somewhere a human can look at it.
resource "google_pubsub_topic" "uploads_dlq" {
  name = "snapp-dlq"

  depends_on = [google_project_service.pubsub]
}

# A dead-letter topic with nothing subscribed to it just silently
# accumulates messages nobody can read. This is what you'd actually pull
# from to inspect/replay failed uploads.
resource "google_pubsub_subscription" "uploads_dlq" {
  name  = "snapp-dlq-sub"
  topic = google_pubsub_topic.uploads_dlq.id
}

# Pub/Sub's own service agent needs explicit permission to move a message
# off the real subscription and onto the dead-letter topic — not automatic
# just because dead_letter_policy is set above.
resource "google_pubsub_subscription_iam_member" "dlq_forwarder_subscriber" {
  subscription = google_pubsub_subscription.uploads.name
  role         = "roles/pubsub.subscriber"
  member       = "serviceAccount:service-${data.google_project.current.number}@gcp-sa-pubsub.iam.gserviceaccount.com"
}

resource "google_pubsub_topic_iam_member" "dlq_forwarder_publisher" {
  topic  = google_pubsub_topic.uploads_dlq.name
  role   = "roles/pubsub.publisher"
  member = "serviceAccount:service-${data.google_project.current.number}@gcp-sa-pubsub.iam.gserviceaccount.com"
}

# NOTE: the bucket -> topic notification itself isn't managed here yet.
# Importing it requires its auto-assigned notification ID (visible via
# `gsutil notification list gs://snappshotz`, e.g. from Cloud Shell), which
# isn't available without gsutil/gcloud. Declaring a fresh
# google_storage_notification without that import would create a *second*
# notification alongside the real one — every upload would fire
# processWorker twice. Add this once the real ID is known.
