# Custom-mode VPC — deliberately not using the "default" auto-mode network
# every new project gets, which creates a subnet in every region and ships
# overly-permissive implicit firewall rules.
resource "google_compute_network" "main" {
  name                    = var.network_name
  auto_create_subnetworks = false

  depends_on = [google_project_service.compute]
}

# One subnet, in the region everything else (Cloud SQL, Artifact Registry,
# Cloud Run) lives in. Used for: the RabbitMQ VM (not created yet), and
# Cloud Run's Direct VPC egress — needed because Cloud SQL uses a private IP
# (decided below), and Cloud Run has no route into this VPC otherwise.
resource "google_compute_subnetwork" "main" {
  name          = "${var.network_name}-${var.region}"
  network       = google_compute_network.main.id
  region        = var.region
  ip_cidr_range = var.subnet_cidr
}

# --- Private Services Access: required for Cloud SQL's private IP ---
# Cloud SQL private IP doesn't live in a regular subnet — the actual instance
# lives in Google's own service-producer project, privately peered to this
# VPC. This reserved range + peering connection is what makes that possible,
# and has to exist before a Cloud SQL instance can be created with a private
# IP in this VPC.
resource "google_compute_global_address" "private_services_range" {
  name          = "${var.network_name}-private-services"
  purpose       = "VPC_PEERING"
  address_type  = "INTERNAL"
  address       = var.private_services_cidr
  prefix_length = 16
  network       = google_compute_network.main.id

  depends_on = [google_project_service.servicenetworking]
}

# Cloud Build private pools peer through this *same* Private Services Access
# connection (Service Networking), not a standalone peering of their own —
# a pool's network_config.peered_network_ip_range has to come from a range
# already reserved here, or pool creation fails with "unable to allocate a
# new block ... outside the IP ranges allocated to the connection".
resource "google_compute_global_address" "cloudbuild_pool_range" {
  name          = "${var.network_name}-cloudbuild-pool"
  purpose       = "VPC_PEERING"
  address_type  = "INTERNAL"
  address       = var.cloudbuild_pool_range
  prefix_length = 24
  network       = google_compute_network.main.id

  depends_on = [google_project_service.servicenetworking]
}

resource "google_service_networking_connection" "private_vpc_connection" {
  network = google_compute_network.main.id
  service = "servicenetworking.googleapis.com"
  reserved_peering_ranges = [
    google_compute_global_address.private_services_range.name,
    google_compute_global_address.cloudbuild_pool_range.name,
  ]

  depends_on = [google_project_service.servicenetworking]
}

# Custom-mode VPCs have no implicit "allow internal traffic" rule — add it
# back explicitly, scoped to just this subnet's range (not 0.0.0.0/0).
resource "google_compute_firewall" "allow_internal" {
  name    = "${var.network_name}-allow-internal"
  network = google_compute_network.main.id

  allow {
    protocol = "tcp"
  }
  allow {
    protocol = "udp"
  }
  allow {
    protocol = "icmp"
  }

  source_ranges = [var.subnet_cidr]
}

# Lets you SSH into VMs in this VPC via Identity-Aware Proxy tunneling —
# GCP's recommended way to reach a VM with no public IP and no open port 22
# to the internet. 35.235.240.0/20 is Google's fixed IAP TCP-forwarding
# range, not something we chose. Only applies to instances we explicitly tag
# "allow-iap-ssh" (e.g. the RabbitMQ VM, once it exists) — not every VM by
# default.
resource "google_compute_firewall" "allow_iap_ssh" {
  name    = "${var.network_name}-allow-iap-ssh"
  network = google_compute_network.main.id

  allow {
    protocol = "tcp"
    ports    = ["22"]
  }

  source_ranges = ["35.235.240.0/20"]
  target_tags   = ["allow-iap-ssh"]
}

# Cloud Router — not used directly, just a prerequisite resource Cloud NAT
# attaches to.
resource "google_compute_router" "main" {
  name    = "${var.network_name}-router"
  network = google_compute_network.main.id
  region  = var.region
}

# Gives VMs with no external IP (e.g. the RabbitMQ VM) a way to reach the
# public internet for outbound requests only — apt-get installing packages,
# pulling the rabbitmq image from Docker Hub, etc. This does not open any
# inbound path; NAT only ever initiates connections outbound.
resource "google_compute_router_nat" "main" {
  name   = "${var.network_name}-nat"
  router = google_compute_router.main.name
  region = var.region

  nat_ip_allocate_option             = "AUTO_ONLY"
  source_subnetwork_ip_ranges_to_nat = "ALL_SUBNETWORKS_ALL_IP_RANGES"
}
