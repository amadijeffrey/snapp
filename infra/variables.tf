variable "project_id" {
  description = "GCP project ID"
  type        = string
  default     = "snapp-516515"
}

variable "region" {
  description = "Default region for all resources — keep this the same across Cloud SQL, Artifact Registry, Cloud Run, etc. to avoid cross-region latency/egress costs"
  type        = string
  default     = "europe-central2"
}

variable "network_name" {
  description = "Name of the custom VPC network"
  type        = string
  default     = "postcards-vpc"
}

variable "subnet_cidr" {
  description = "Primary IP range for the main subnet"
  type        = string
  default     = "10.0.0.0/20"
}

variable "private_services_cidr" {
  description = "Reserved range for Private Services Access (VPC peering with Google's service producer network, e.g. Cloud SQL private IP) — must not overlap subnet_cidr"
  type        = string
  default     = "10.8.0.0"
}

variable "cloudbuild_pool_range" {
  description = "Reserved /24 range for Cloud Build's private pool — allocated from the same Private Services Access connection as Cloud SQL (see network.tf), not a standalone peering. Must not overlap subnet_cidr or private_services_cidr."
  type        = string
  default     = "10.9.0.0"
}

variable "frontend_origin" {
  description = "Origin(s) the api-gateway's CORS policy allows (comma-separated), e.g. https://app.example.com. Defaults to '*' since no frontend is deployed yet — tighten this once one exists."
  type        = string
  default     = "*"
}
