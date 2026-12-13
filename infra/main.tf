terraform {
  required_version = ">= 1.5"

  required_providers {
    google = {
      source  = "hashicorp/google"
      version = "~> 5.0"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }
  }

  # This bucket must already exist before `terraform init` — Terraform can't
  # create the very bucket its own state lives in. Create it once, manually:
  #   gsutil mb -p snapp-516515 -l us-central1 gs://snapp-516515-tfstate
  #   gsutil versioning set on gs://snapp-516515-tfstate
  backend "gcs" {
    bucket = "snappshotz-tfstate"
    prefix = "postcards"
  }
}

provider "google" {
  project = var.project_id
  region  = var.region
}
