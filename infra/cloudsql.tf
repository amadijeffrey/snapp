# Cloud SQL instance names aren't reusable for about a week after deletion.
# A short random suffix means a future replace (e.g. a change to an
# immutable setting) never collides with the name this instance already
# used.
resource "random_id" "cloudsql_suffix" {
  byte_length = 4
}

# Same reasoning as the RabbitMQ VM's password: generated so it's never
# typed into a file that could be committed. special=false because this
# goes straight into a postgresql:// URL (postgresql://postcards:<password>@...)
# the same way the RabbitMQ password goes into an amqp:// URL.
resource "random_password" "cloudsql" {
  length  = 24
  special = false
}

# One Postgres server, matching docker-compose.yml's postgres:16-alpine —
# the 4 services' databases live on it as separate google_sql_database
# resources below, not as 4 separate instances.
resource "google_sql_database_instance" "main" {
  name             = "postcards-db-${random_id.cloudsql_suffix.hex}"
  database_version = "POSTGRES_16"
  region           = var.region

  settings {
    tier              = "db-f1-micro"
    availability_type = "ZONAL"

    ip_configuration {
      # No public IP — reachable only over the VPC (the same private-network
      # path Cloud Run's Direct VPC egress uses, per the comment in
      # network.tf written when this peering was first set up).
      ipv4_enabled    = false
      private_network = google_compute_network.main.id
    }

    backup_configuration {
      enabled = true
    }
  }

  # Cloud SQL's private IP depends on the Private Services Access peering
  # actually being established first — a known race if this isn't explicit,
  # since nothing else here references that connection directly.
  depends_on = [
    google_service_networking_connection.private_vpc_connection,
    google_project_service.sqladmin,
  ]

  # Default in recent provider versions, but set explicitly so it's obvious:
  # `terraform destroy` will refuse to delete this instance (and the user
  # data in it) unless this is turned off first.
  deletion_protection = true
}

# One shared user across all 4 databases, matching the local docker-compose
# setup (one "postcards" user for everything) rather than introducing
# per-service credential isolation that doesn't exist anywhere else in this
# project yet.
resource "google_sql_user" "app" {
  name     = "postcards"
  instance = google_sql_database_instance.main.name
  password = random_password.cloudsql.result
}

# Matches docker/init-db.sql exactly.
resource "google_sql_database" "user_db" {
  name     = "user_db"
  instance = google_sql_database_instance.main.name
}

resource "google_sql_database" "post_db" {
  name     = "post_db"
  instance = google_sql_database_instance.main.name
}

resource "google_sql_database" "timeline_db" {
  name     = "timeline_db"
  instance = google_sql_database_instance.main.name
}

resource "google_sql_database" "search_db" {
  name     = "search_db"
  instance = google_sql_database_instance.main.name
}

output "cloudsql_private_ip" {
  description = "Private IP of the Cloud SQL instance — use as the host in each service's DATABASE_URL"
  value       = google_sql_database_instance.main.private_ip_address
}

output "cloudsql_password" {
  description = "Generated password for the 'postcards' DB user"
  value       = random_password.cloudsql.result
  sensitive   = true
}
