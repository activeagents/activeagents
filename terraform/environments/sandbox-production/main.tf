# Independent state. Provision before connecting the production app.
terraform {
  required_version = ">= 1.7.0"
  required_providers {
    google = {
      source  = "hashicorp/google"
      version = "~> 5.0"
    }
  }
  backend "gcs" {
    bucket = "active-agents-platform-terraform-state"
    prefix = "sandbox-production"
  }
}

locals {
  sandbox = jsondecode(file("${path.module}/../production/sandbox.json"))
  region  = "us-central1"
}

provider "google" {
  project = local.sandbox.project
  region  = local.region
}

variable "host_running" {
  description = "Stop only after disabling checkouts and draining sessions."
  type        = bool
  default     = true
}

data "google_project" "sandbox" {
  project_id = local.sandbox.project
  lifecycle {
    postcondition {
      condition     = tostring(self.number) == local.sandbox.project_number
      error_message = "Verify the sandbox project number used by the platform secret mounts."
    }
  }
}

resource "google_project_service" "sandbox" {
  for_each           = toset(["compute.googleapis.com", "secretmanager.googleapis.com", "iap.googleapis.com", "oslogin.googleapis.com"])
  service            = each.key
  disable_on_destroy = false

  lifecycle {
    precondition {
      condition     = !contains([local.sandbox.platform, "activeagents-staging"], local.sandbox.project)
      error_message = "Use a dedicated sandbox project outside the platform and staging."
    }
  }
}

resource "google_compute_network" "sandbox" {
  name                    = local.sandbox.network
  auto_create_subnetworks = false
  depends_on              = [google_project_service.sandbox]
}

resource "google_compute_subnetwork" "sandbox" {
  name          = local.sandbox.network
  ip_cidr_range = local.sandbox.subnet
  network       = google_compute_network.sandbox.id
  region        = local.region
}

# Production Cloud Run already has a connector in the platform project.
resource "google_compute_network_peering" "platform" {
  name                 = "sandbox-production-platform"
  network              = google_compute_network.sandbox.self_link
  peer_network         = "projects/${local.sandbox.platform}/global/networks/activeagents-production"
  export_custom_routes = true
  import_custom_routes = false
}

module "incus_host" {
  source = "../../modules/incus-host"

  project_id          = local.sandbox.project
  region              = local.region
  zone                = "${local.region}-a"
  environment         = "production"
  network_id          = google_compute_network.sandbox.id
  subnet_id           = google_compute_subnetwork.sandbox.id
  internal_ip         = cidrhost(local.sandbox.subnet, 2)
  machine_type        = "e2-standard-4"
  disk_size_gb        = 100
  running             = var.host_running
  app_service_account = "activeagents-production@${local.sandbox.platform}.iam.gserviceaccount.com"
  app_source_ranges   = [local.sandbox.connector]
  depends_on          = [google_project_service.sandbox]
}

output "incus_api_url" {
  value = module.incus_host.incus_api_url
  precondition {
    condition     = local.sandbox.bridge == module.incus_host.bridge_cidr
    error_message = "The platform must block the Incus bridge subnet."
  }
}

output "egress_acl_command" {
  value = module.incus_host.egress_acl_command
}

output "server_cert_command" {
  value = module.incus_host.server_cert_command
}
