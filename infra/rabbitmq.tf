# Generated instead of hand-picked so the password never has to be typed
# into a file that could end up committed (this repo has already had one
# secret-leak cleanup — see git log). special=false because this value is
# embedded directly in an amqp:// URL later (amqp://postcards:<password>@...)
# and special characters there would need URL-encoding everywhere it's used.
resource "random_password" "rabbitmq" {
  length  = 24
  special = false
}

# RabbitMQ's own data directory, on a disk separate from the boot disk.
# A GCE boot disk already survives stop/start and reboots, but if the
# instance ever needs replacing (e.g. a config change that forces
# recreation), a boot-disk-only setup would take every queued/unacked
# message with it. Keeping mnesia on its own disk means a future replace
# can be done without losing the backlog.
resource "google_compute_disk" "rabbitmq_data" {
  name = "rabbitmq-data"
  type = "pd-balanced"
  zone = "${var.region}-a"
  size = 10

  depends_on = [google_project_service.compute]
}

resource "google_compute_instance" "rabbitmq" {
  name         = "rabbitmq"
  machine_type = "e2-small"
  zone         = "${var.region}-a"

  # Only tag that matters here — grants IAP SSH per the allow_iap_ssh
  # firewall rule in network.tf. Nothing else reaches this VM from outside
  # the VPC (see the network_interface comment below).
  tags = ["allow-iap-ssh"]

  boot_disk {
    initialize_params {
      image = "debian-cloud/debian-12"
      size  = 20
    }
  }

  attached_disk {
    source      = google_compute_disk.rabbitmq_data.id
    device_name = "rabbitmq-data"
  }

  network_interface {
    subnetwork = google_compute_subnetwork.main.id
    # Deliberately no access_config block — this gives the instance no
    # external IP. It's reachable only from inside the VPC (other services,
    # including Cloud Run via Direct VPC egress) and for admin SSH via the
    # IAP tunnel the allow_iap_ssh firewall rule already allows.
  }

  # Runs the same image/tag as docker-compose.yml's rabbitmq service, so
  # local dev and this VM behave identically. Idempotent: safe to re-run on
  # every boot (GCE re-runs startup-script on every boot, not just the
  # first), since it only formats the data disk if it has no filesystem yet
  # and only mounts it if not already mounted.
  metadata_startup_script = <<-EOT
    #!/usr/bin/env bash
    set -euo pipefail

    DEVICE=/dev/disk/by-id/google-rabbitmq-data
    MOUNT_POINT=/mnt/rabbitmq-data

    if ! blkid "$DEVICE" >/dev/null 2>&1; then
      mkfs.ext4 -F "$DEVICE"
    fi

    mkdir -p "$MOUNT_POINT"
    if ! mountpoint -q "$MOUNT_POINT"; then
      mount "$DEVICE" "$MOUNT_POINT"
    fi
    mkdir -p "$MOUNT_POINT/mnesia"

    if ! command -v docker >/dev/null 2>&1; then
      apt-get update
      apt-get install -y docker.io
    fi

    docker rm -f rabbitmq >/dev/null 2>&1 || true

    docker run -d \
      --name rabbitmq \
      --restart unless-stopped \
      -p 5672:5672 \
      -p 15672:15672 \
      -e RABBITMQ_DEFAULT_USER=postcards \
      -e RABBITMQ_DEFAULT_PASS="${random_password.rabbitmq.result}" \
      -v "$MOUNT_POINT/mnesia:/var/lib/rabbitmq/mnesia" \
      rabbitmq:3.13-management-alpine
  EOT

  depends_on = [google_project_service.compute]
}

output "rabbitmq_internal_ip" {
  description = "Private IP of the RabbitMQ VM — use in RABBITMQ_URL for each service (e.g. amqp://postcards:<password>@<this ip>:5672)"
  value       = google_compute_instance.rabbitmq.network_interface[0].network_ip
}

output "rabbitmq_password" {
  description = "Generated RabbitMQ password for the 'postcards' user"
  value       = random_password.rabbitmq.result
  sensitive   = true
}
