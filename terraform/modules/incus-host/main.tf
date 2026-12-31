# Incus Host VM on GCP
#
# Creates a Compute Engine VM to run Incus for sandbox containers.
# This provides a cloud-agnostic container runtime on GCP infrastructure.
#
# Usage:
#   module "incus_host" {
#     source       = "../../modules/incus-host"
#     project_id   = "your-project"
#     environment  = "staging"
#     network_id   = google_compute_network.main.id
#     subnet_id    = google_compute_subnetwork.main.id
#   }

terraform {
  required_providers {
    google = {
      source  = "hashicorp/google"
      version = ">= 5.0"
    }
  }
}

# -----------------------------------------------------------------------------
# Variables
# -----------------------------------------------------------------------------

variable "project_id" {
  description = "GCP project ID"
  type        = string
}

variable "region" {
  description = "GCP region"
  type        = string
  default     = "us-central1"
}

variable "zone" {
  description = "GCP zone"
  type        = string
  default     = "us-central1-a"
}

variable "environment" {
  description = "Environment name (staging, production)"
  type        = string
}

variable "network_id" {
  description = "VPC network ID"
  type        = string
}

variable "subnet_id" {
  description = "Subnet ID"
  type        = string
}

variable "internal_ip" {
  description = "Private IPv4 address for a stable API URL. Leave null for GCE allocation."
  type        = string
  default     = null
}

variable "machine_type" {
  description = "VM machine type"
  type        = string
  default     = "n2-standard-8" # 8 vCPU, 32GB RAM
}

variable "disk_size_gb" {
  description = "Boot disk size in GB"
  type        = number
  default     = 200
}

variable "running" {
  description = "Desired power state of the host VM: true runs it, false stops it in place (desired_status TERMINATED). A stopped host keeps its disk, image, certificates and internal IP."
  type        = bool
  default     = true
}

variable "enable_gpu" {
  description = "Enable GPU support"
  type        = bool
  default     = false
}

variable "gpu_type" {
  description = "GPU accelerator type (if enabled)"
  type        = string
  default     = "nvidia-tesla-t4"
}

variable "gpu_count" {
  description = "Number of GPUs (if enabled)"
  type        = number
  default     = 1
}

variable "allowed_source_ranges" {
  description = "IP ranges allowed to access Incus API"
  type        = list(string)
  default     = [] # Empty = only Cloud Run via VPC connector
}

variable "app_service_account" {
  description = "Email of the app's service account, which reads the Incus client certificate and key. Null grants nobody read access."
  type        = string
  default     = null
}

variable "app_source_ranges" {
  description = "Ranges the platform app reaches this host from: its Cloud Run VPC connector's subnet. When set, only these reach the Incus API on 8443 and the containers' app port 8080 on the bridge, the VPC routes the bridge to the host, and the host may forward for it (can_ip_forward). Empty (the default) changes nothing."
  type        = list(string)
  default     = []

  validation {
    condition = alltrue([
      for range in var.app_source_ranges :
      !strcontains(range, ":") && can(cidrsubnet(range, 0, 0)) && try(cidrsubnet(range, 0, 0) == range, false)
    ])
    error_message = "Each entry must be an IPv4 network in CIDR form, such as 10.8.0.0/28."
  }
}

variable "sandbox_egress_reject_ranges" {
  description = "IPv4 ranges no sandbox container may reach. Every address of the host is rejected as well, except DNS and DHCP on the bridge."
  type        = list(string)
  default = [
    "169.254.0.0/16", # link-local, including the metadata server
    "10.0.0.0/8",
    "172.16.0.0/12",
    "192.168.0.0/16",
  ]

  validation {
    condition = length(var.sandbox_egress_reject_ranges) > 0 && alltrue([
      for range in var.sandbox_egress_reject_ranges :
      !strcontains(range, ":") && can(cidrsubnet(range, 0, 0)) && try(cidrsubnet(range, 0, 0) == range, false)
    ])
    error_message = "Each entry must be an IPv4 network in CIDR form, such as 10.0.0.0/8. The bridge has no IPv6, so IPv6 ranges are added only when IPv6 is turned on."
  }
}

variable "host_project_roles" {
  description = "Project-level roles for the host's service account. Only the log, metric and trace writer roles are accepted. Grant any other access on the one resource that needs it."
  type        = list(string)
  default = [
    "roles/logging.logWriter",
    "roles/monitoring.metricWriter",
  ]
}

locals {
  # The only roles the host's service account may hold project-wide. Each one
  # writes telemetry and reads nothing. Before adding a role, check that it has
  # no path to data or to another service account.
  permitted_host_project_roles = [
    "roles/logging.logWriter",
    "roles/monitoring.metricWriter",
    "roles/cloudtrace.agent",
  ]

  # Installed on the host so the egress ACL has one implementation, shared with
  # hosts built without Terraform.
  setup_script_base64 = base64encode(file("${path.module}/../../../scripts/setup-incus-host.sh"))

  # incusbr0's subnet: ipv4.address in the startup script's preseed. Containers
  # take addresses from it, and the app polls them on 8080.
  bridge_cidr = "10.100.0.0/24"

  serves_app = length(var.app_source_ranges) > 0

  labels = {
    environment = var.environment
    service     = "incus-sandboxes"
    managed_by  = "terraform"
  }
}

# -----------------------------------------------------------------------------
# Service Account
# -----------------------------------------------------------------------------

resource "google_service_account" "incus_host" {
  account_id   = "incus-host-${var.environment}"
  display_name = "Incus Host Service Account"
  project      = var.project_id
}

# Sandbox code runs on this host and can be hostile, so the account stops at
# writing telemetry project-wide. scripts/check-incus-host-iam.sh catches a
# project-level grant to it declared outside this resource.
resource "google_project_iam_member" "host_project_roles" {
  for_each = toset(var.host_project_roles)

  project = var.project_id
  role    = each.value
  member  = "serviceAccount:${google_service_account.incus_host.email}"

  lifecycle {
    precondition {
      condition     = contains(local.permitted_host_project_roles, each.value)
      error_message = "${each.value} is not one of the project-level roles the Incus host may hold (${join(", ", local.permitted_host_project_roles)}). Grant access on the one resource it needs instead."
    }
  }
}

moved {
  from = google_project_iam_member.incus_logging
  to   = google_project_iam_member.host_project_roles["roles/logging.logWriter"]
}

moved {
  from = google_project_iam_member.incus_monitoring
  to   = google_project_iam_member.host_project_roles["roles/monitoring.metricWriter"]
}

# -----------------------------------------------------------------------------
# Incus client credentials
# -----------------------------------------------------------------------------

# The host generates the client certificate and key at first boot and adds them
# here as versions. It can add versions to these two secrets and read none.
resource "google_secret_manager_secret" "client_credentials" {
  for_each = toset(["cert", "key"])

  project   = var.project_id
  secret_id = "incus-client-${each.key}-${var.environment}"
  labels    = local.labels

  replication {
    auto {}
  }
}

resource "google_secret_manager_secret_iam_member" "host_publishes_client_credentials" {
  for_each = google_secret_manager_secret.client_credentials

  project   = var.project_id
  secret_id = each.value.secret_id
  role      = "roles/secretmanager.secretVersionAdder"
  member    = "serviceAccount:${google_service_account.incus_host.email}"
}

resource "google_secret_manager_secret_iam_member" "app_reads_client_credentials" {
  for_each = {
    for kind, secret in google_secret_manager_secret.client_credentials :
    kind => secret.secret_id if var.app_service_account != null
  }

  project   = var.project_id
  secret_id = each.value
  role      = "roles/secretmanager.secretAccessor"
  member    = "serviceAccount:${var.app_service_account}"
}

# The daemon's own certificate, which the app verifies it with
# (INCUS_SERVER_CA_PATH). The host makes it name its internal IP and adds it
# here as a version, under the same bindings as the client credentials.
resource "google_secret_manager_secret" "server_cert" {
  project   = var.project_id
  secret_id = "incus-server-cert-${var.environment}"
  labels    = local.labels

  replication {
    auto {}
  }
}

resource "google_secret_manager_secret_iam_member" "host_publishes_server_cert" {
  project   = var.project_id
  secret_id = google_secret_manager_secret.server_cert.secret_id
  role      = "roles/secretmanager.secretVersionAdder"
  member    = "serviceAccount:${google_service_account.incus_host.email}"
}

resource "google_secret_manager_secret_iam_member" "app_reads_server_cert" {
  count = var.app_service_account != null ? 1 : 0

  project   = var.project_id
  secret_id = google_secret_manager_secret.server_cert.secret_id
  role      = "roles/secretmanager.secretAccessor"
  member    = "serviceAccount:${var.app_service_account}"
}

# -----------------------------------------------------------------------------
# Firewall Rules
# -----------------------------------------------------------------------------

resource "google_compute_firewall" "incus_api" {
  name    = "incus-api-${var.environment}"
  network = var.network_id
  project = var.project_id

  allow {
    protocol = "tcp"
    ports    = ["8443"] # Incus API
  }

  # The app's range when it is set, so nothing else on a peered network
  # reaches the API; otherwise as before.
  source_ranges = (
    local.serves_app ? distinct(concat(var.app_source_ranges, var.allowed_source_ranges)) :
    length(var.allowed_source_ranges) > 0 ? var.allowed_source_ranges : ["10.0.0.0/8"]
  )
  target_tags = ["incus-host"]
}

# The app reaches each container's app (and the MCP server it serves) at
# http://<container_ip>:8080. The packets arrive at the host through
# google_compute_route.bridge, so the rule targets the host and matches the
# bridge as their destination.
resource "google_compute_firewall" "bridge_app" {
  count = local.serves_app ? 1 : 0

  name    = "incus-bridge-app-${var.environment}"
  network = var.network_id
  project = var.project_id

  allow {
    protocol = "tcp"
    ports    = ["8080"]
  }

  source_ranges      = var.app_source_ranges
  destination_ranges = [local.bridge_cidr]
  target_tags        = ["incus-host"]
}

# Sends the bridge's subnet to the host, which forwards it to incusbr0. A
# peered VPC that imports custom routes (the platform's) learns it too.
resource "google_compute_route" "bridge" {
  count = local.serves_app ? 1 : 0

  name              = "incus-bridge-${var.environment}"
  project           = var.project_id
  network           = var.network_id
  dest_range        = local.bridge_cidr
  next_hop_instance = google_compute_instance.incus_host.self_link
  priority          = 1000
}

resource "google_compute_firewall" "incus_health" {
  name    = "incus-health-${var.environment}"
  network = var.network_id
  project = var.project_id

  allow {
    protocol = "tcp"
    ports    = ["80", "443"] # Health checks
  }

  source_ranges = ["130.211.0.0/22", "35.191.0.0/16"] # GCP health checkers
  target_tags   = ["incus-host"]
}

# Operator SSH through Identity-Aware Proxy only (gcloud compute ssh
# --tunnel-through-iap): the runbook's host steps (startup script re-run,
# app-runtime image build, server certificate) need a shell, and nothing else
# reaches port 22.
resource "google_compute_firewall" "iap_ssh" {
  name    = "incus-iap-ssh-${var.environment}"
  network = var.network_id
  project = var.project_id

  allow {
    protocol = "tcp"
    ports    = ["22"]
  }

  source_ranges = ["35.235.240.0/20"] # IAP TCP forwarding
  target_tags   = ["incus-host"]
}

# -----------------------------------------------------------------------------
# Compute Instance
# -----------------------------------------------------------------------------

resource "google_compute_instance" "incus_host" {
  name         = "incus-host-${var.environment}"
  machine_type = var.machine_type
  zone         = var.zone
  project      = var.project_id

  tags = ["incus-host", "sandbox-host"]

  # Receives packets for the bridge's addresses and sends the containers'
  # replies with their own source address. The provider changes it in place
  # (instances.update). Unset means the provider's default, false, so a host
  # that does not serve the app plans no change.
  can_ip_forward = local.serves_app ? true : null

  # The up/down switch (var.running). Stopping and starting are in-place
  # updates, and so is a machine type change on a stopped host.
  desired_status            = var.running ? "RUNNING" : "TERMINATED"
  allow_stopping_for_update = true

  boot_disk {
    initialize_params {
      image = "ubuntu-os-cloud/ubuntu-2204-lts"
      size  = var.disk_size_gb
      type  = "pd-ssd"
    }
  }

  # GPU configuration (optional)
  dynamic "guest_accelerator" {
    for_each = var.enable_gpu ? [1] : []
    content {
      type  = var.gpu_type
      count = var.gpu_count
    }
  }

  # GPU requires on-host maintenance disabled
  scheduling {
    on_host_maintenance = var.enable_gpu ? "TERMINATE" : "MIGRATE"
    automatic_restart   = true
    preemptible         = false
  }

  network_interface {
    subnetwork = var.subnet_id
    network_ip = var.internal_ip

    # External IP for initial setup (can be removed later)
    access_config {
      // Ephemeral IP
    }
  }

  service_account {
    email  = google_service_account.incus_host.email
    scopes = ["cloud-platform"]
  }

  metadata = {
    enable-oslogin = "TRUE"
  }

  metadata_startup_script = <<-SCRIPT
    #!/bin/bash
    set -euo pipefail

    # Log everything
    exec > >(tee /var/log/startup-script.log) 2>&1
    echo "Starting Incus host setup at $(date)"

    # GCE executes metadata scripts again on boot. Preserve the initialized
    # project, image and trust store across a stop/start. The external
    # address is ephemeral and changes on every start, so the egress ACL's
    # "every address of this host" rule is rebuilt from the current ones.
    if [ -f /var/lib/incus/.activeagents-initialized ]; then
      systemctl start incus
      incus admin waitready --timeout=120
      SANDBOX_EGRESS_REJECT='${join(",", var.sandbox_egress_reject_ranges)}' /usr/local/sbin/setup-incus-host egress-acl
      exit 0
    fi

    # Install dependencies
    apt-get update
    apt-get install -y curl wget apt-transport-https ca-certificates gnupg

    # Add Zabbly repository for Incus
    mkdir -p /etc/apt/keyrings
    curl -fsSL https://pkgs.zabbly.com/key.asc | gpg --batch --yes --dearmor -o /etc/apt/keyrings/zabbly.gpg

    cat > /etc/apt/sources.list.d/zabbly-incus-stable.list << EOF
    deb [signed-by=/etc/apt/keyrings/zabbly.gpg] https://pkgs.zabbly.com/incus/stable $(lsb_release -cs) main
    EOF

    apt-get update
    # Zabbly ships the daemon and client as incus; incus-tools no longer exists.
    apt-get install -y incus

    # Initialize Incus with preseed config
    cat << 'PRESEED' | incus admin init --preseed
    config:
      core.https_address: "[::]:8443"
      images.auto_update_interval: 6

    networks:
      - name: incusbr0
        type: bridge
        config:
          ipv4.address: 10.100.0.1/24
          ipv4.nat: "true"
          ipv4.dhcp.ranges: 10.100.0.10-10.100.0.254
          ipv6.address: none

    storage_pools:
      - name: default
        driver: dir
        config:
          source: /var/lib/incus/storage-pools/default

    profiles:
      - name: default
        config: {}
        devices:
          eth0:
            name: eth0
            network: incusbr0
            type: nic
          root:
            path: /
            pool: default
            type: disk
            size: 20GB
    PRESEED

    # Restrict sandbox egress before any container exists
    echo '${local.setup_script_base64}' | base64 -d > /usr/local/sbin/setup-incus-host
    chmod 0755 /usr/local/sbin/setup-incus-host
    SANDBOX_EGRESS_REJECT='${join(",", var.sandbox_egress_reject_ranges)}' /usr/local/sbin/setup-incus-host egress-acl

    # Create sandbox project
    incus project create agent-sandboxes \
      -c features.images=true \
      -c features.profiles=true

    # Create restricted sandbox profile
    incus project switch agent-sandboxes
    incus profile create sandbox-restricted

    incus profile set sandbox-restricted security.nesting=false
    incus profile set sandbox-restricted security.privileged=false
    incus profile set sandbox-restricted security.idmap.isolated=true
    incus profile set sandbox-restricted limits.cpu=2
    incus profile set sandbox-restricted limits.memory=2GB
    incus profile set sandbox-restricted limits.processes=500

    incus profile device add sandbox-restricted eth0 nic network=incusbr0 name=eth0
    incus profile device add sandbox-restricted root disk pool=default path=/ size=10GB

    incus project switch default

    # Setup GPU passthrough if enabled
    %{if var.enable_gpu}
    # Install NVIDIA drivers
    apt-get install -y nvidia-driver-535 nvidia-container-toolkit

    # Configure Incus for GPU
    cat > /etc/incus/gpu.conf << 'GPUCONF'
    nvidia.runtime = true
    GPUCONF
    %{endif}

    # Generate client certificate for Rails app
    mkdir -p /etc/incus/certs
    openssl req -x509 -newkey rsa:4096 -keyout /etc/incus/certs/client.key \
      -out /etc/incus/certs/client.crt -days 365 -nodes \
      -subj "/CN=activeagents-client"

    # Add client cert to Incus trust store
    incus config trust add-certificate /etc/incus/certs/client.crt --name activeagents

    # Publish the certs as new versions of the Terraform-managed secrets. A
    # fresh IAM grant can take minutes to apply, so retry before giving up.
    publish_secret() {
      for attempt in 1 2 3 4 5 6 7 8 9 10; do
        gcloud secrets versions add "$1" --data-file="$2" --project=${var.project_id} && return 0
        echo "Publishing $1 failed (attempt $attempt), retrying in 30s"
        sleep 30
      done
      return 1
    }
    publish_secret ${google_secret_manager_secret.client_credentials["cert"].secret_id} /etc/incus/certs/client.crt
    publish_secret ${google_secret_manager_secret.client_credentials["key"].secret_id} /etc/incus/certs/client.key

    # The certificate Incus generated names only this host's name and loopback
    # addresses, and the app checks the internal IP it connects to against it.
    # Make it name that IP, then publish it for the app to verify the daemon.
    INTERNAL_IP=$(curl -fsS -H 'Metadata-Flavor: Google' http://169.254.169.254/computeMetadata/v1/instance/network-interfaces/0/ip)
    /usr/local/sbin/setup-incus-host server-cert "$INTERNAL_IP"
    publish_secret ${google_secret_manager_secret.server_cert.secret_id} /var/lib/incus/server.crt

    # Remove each sandbox once its session's user.expires_at has passed. The
    # startup script runs only when the VM is created; a running host gets a
    # newer reaper from scripts/build-app-runtime-image.sh.
    echo '${base64encode(file("${path.module}/../../../scripts/incus/cleanup-sandboxes.sh"))}' | base64 -d > /usr/local/bin/cleanup-sandboxes.sh
    chmod +x /usr/local/bin/cleanup-sandboxes.sh

    cat > /etc/cron.d/incus-sandbox-cleanup << 'CRON'
    */5 * * * * root INCUS_PROJECT=agent-sandboxes /usr/local/bin/cleanup-sandboxes.sh
    CRON

    # Enable and start services
    systemctl enable incus
    systemctl restart incus

    touch /var/lib/incus/.activeagents-initialized
    echo "Incus host setup complete at $(date)"
  SCRIPT

  labels = {
    environment = var.environment
    service     = "incus-sandboxes"
    managed_by  = "terraform"
  }

  lifecycle {
    ignore_changes = [
      metadata_startup_script, # Don't recreate for script changes
    ]
  }

  # The first boot publishes the client credentials and the server
  # certificate, which needs the grants.
  depends_on = [
    google_secret_manager_secret_iam_member.host_publishes_client_credentials,
    google_secret_manager_secret_iam_member.host_publishes_server_cert,
  ]
}

# -----------------------------------------------------------------------------
# Health Check
# -----------------------------------------------------------------------------

resource "google_compute_health_check" "incus" {
  name    = "incus-health-${var.environment}"
  project = var.project_id

  tcp_health_check {
    port = 8443
  }

  check_interval_sec  = 30
  timeout_sec         = 10
  healthy_threshold   = 2
  unhealthy_threshold = 3
}

# -----------------------------------------------------------------------------
# Instance Group (for load balancing if needed)
# -----------------------------------------------------------------------------

resource "google_compute_instance_group" "incus" {
  name    = "incus-group-${var.environment}"
  zone    = var.zone
  project = var.project_id

  instances = [google_compute_instance.incus_host.id]

  named_port {
    name = "incus-api"
    port = 8443
  }
}

# -----------------------------------------------------------------------------
# Outputs
# -----------------------------------------------------------------------------

output "instance_name" {
  description = "Incus host instance name"
  value       = google_compute_instance.incus_host.name
}

output "instance_ip" {
  description = "Incus host internal IP"
  value       = google_compute_instance.incus_host.network_interface[0].network_ip
}

output "instance_external_ip" {
  description = "Incus host external IP (for initial setup)"
  value       = google_compute_instance.incus_host.network_interface[0].access_config[0].nat_ip
}

output "incus_api_url" {
  description = "Incus API URL (internal)"
  value       = "https://${google_compute_instance.incus_host.network_interface[0].network_ip}:8443"
}

output "service_account_email" {
  description = "Incus host service account"
  value       = google_service_account.incus_host.email
}

output "bridge_cidr" {
  description = "Subnet of the container bridge (incusbr0)"
  value       = local.bridge_cidr
}

output "client_cert_secret" {
  description = "Secret Manager secret for client certificate"
  value       = google_secret_manager_secret.client_credentials["cert"].secret_id
}

output "client_key_secret" {
  description = "Secret Manager secret for client key"
  value       = google_secret_manager_secret.client_credentials["key"].secret_id
}

output "server_cert_secret" {
  description = "Secret Manager secret for the daemon's server certificate"
  value       = google_secret_manager_secret.server_cert.secret_id
}

output "server_cert_command" {
  description = "Makes the running host's server certificate name its internal IP and publishes it, for a host whose startup script predates that step. Run it from the repository root."
  value       = "gcloud compute ssh ${google_compute_instance.incus_host.name} --project=${var.project_id} --zone=${var.zone} --tunnel-through-iap --command=\"sudo env INCUS_SERVER_CERT_SECRET=${google_secret_manager_secret.server_cert.secret_id} INCUS_SECRET_PROJECT=${var.project_id} bash -s server-cert ${google_compute_instance.incus_host.network_interface[0].network_ip}\" < scripts/setup-incus-host.sh"
}

output "egress_acl_command" {
  description = "Applies the sandbox egress ACL to the running host, which keeps the startup script it was created with. Run it from the repository root."
  value       = "gcloud compute ssh ${google_compute_instance.incus_host.name} --project=${var.project_id} --zone=${var.zone} --tunnel-through-iap --command=\"sudo env SANDBOX_EGRESS_REJECT='${join(",", var.sandbox_egress_reject_ranges)}' bash -s egress-acl\" < scripts/setup-incus-host.sh"
}
