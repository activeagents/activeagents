# Staging environment configuration for ActiveAgents

terraform {
  required_version = ">= 1.5.0"
  # Backend configured in backend.tf
}

provider "google" {
  project = var.project_id
  region  = var.region
}

provider "google-beta" {
  project = var.project_id
  region  = var.region
}

module "activeagents" {
  source = "../../"

  project_id  = var.project_id
  region      = var.region
  environment = "staging"

  staging_stripe = {
    account_id       = var.stripe_expected_account_id
    monthly_price_id = var.stripe_pro_monthly_price_id
    annual_price_id  = var.stripe_pro_annual_price_id
  }

  # Cloud Run configuration
  image         = var.image
  min_instances = 0 # Scale to zero for cost savings
  max_instances = 5
  cpu           = var.cpu    # 2 vCPUs for benchmark API and concurrent operations
  memory        = var.memory # 2Gi for Rails 8 + ActionCable

  # Solid Queue in its own always-on instance, as on production. Staging's
  # web instances scale to zero, so without it nothing ran jobs between visits.
  jobs_cpu       = "1"
  jobs_instances = 1

  # Email configuration
  mailer_from_address = var.mailer_from_address
  app_host            = var.app_host

  # Sandbox configuration for agent execution (ephemeral containers)
  sandbox_cpu              = var.sandbox_cpu    # 4 vCPUs for parallel Ractor/Thread execution
  sandbox_memory           = var.sandbox_memory # 4Gi for LLM context and agent workloads
  max_persistent_sandboxes = 3                  # Limited by quota (4 CPUs × 3 = 12 < 20 quota)

  # The sandbox-staging Incus host. Every switch stays off until
  # docs/infrastructure/app-runtime.md (Connecting staging to its Incus host)
  # says to turn it on; checkout sandboxes also wait for the host's egress
  # controls (https://github.com/activeagents/activeagents/issues/150).
  enable_incus_backend      = var.enable_incus_backend
  incus_api_url             = var.incus_api_url
  incus_secret_project      = var.incus_secret_project
  incus_host_network        = var.incus_host_network
  incus_host_ranges         = var.incus_host_ranges
  incus_app_runtime_enabled = var.incus_app_runtime_enabled

  # Claude Code in sandboxes
  claude_code_auth                 = var.claude_code_auth
  claude_code_hosted_login_enabled = var.claude_code_hosted_login_enabled

  # Database configuration (smaller for staging)
  database_tier = "db-f1-micro"

  # Access control
  allow_public_access = var.allow_public_access
  authorized_domain   = var.authorized_domain
  ci_service_account  = var.ci_service_account

  # Load Balancer for public access (bypasses org policy restrictions)
  # NOTE: IAP is configured manually via gcloud (see modules/load-balancer/main.tf)
  enable_load_balancer = var.enable_load_balancer
  lb_domain            = var.lb_existing_ssl_cert_name == null ? (var.enable_dns ? "staging.${var.dns_domain}" : var.lb_domain) : null
  # Include apex domain in SSL cert when enable_apex_domain is true (only if not using existing cert)
  lb_additional_domains = var.lb_existing_ssl_cert_name == null && var.enable_apex_domain ? [var.dns_domain] : var.lb_additional_domains
  # Use existing SSL cert if specified (avoids provisioning delays)
  lb_existing_ssl_cert_name = var.lb_existing_ssl_cert_name
  # Domains added after the existing cert was issued (api subdomain, alias
  # domains) each get their own managed cert attached alongside it
  lb_extra_managed_domains = var.lb_extra_managed_domains
  # Whole domains served by this app with host-split landers
  alias_domains = var.alias_domains
  enable_cdn    = var.enable_cdn

  # DNS configuration
  enable_dns = var.enable_dns
  dns_domain = var.dns_domain

  # Apex domain - point activeagents.ai to LB instead of Framer
  enable_apex_domain = var.enable_apex_domain

  # Which load balancer the public hostnames resolve to: this one while
  # public_lb_ip is null, production's once dns.tfvars names it
  public_lb_ip = var.public_lb_ip

  # Framer website (during migration)
  framer_ips       = var.framer_ips
  framer_www_cname = var.framer_www_cname

  # Email and verification records
  mx_records             = var.mx_records
  txt_records            = var.txt_records
  dmarc_record           = var.dmarc_record
  additional_txt_records = var.additional_txt_records

  # Subdomain email records (e.g., Loops dev.activeagents.ai)
  subdomain_mx_records     = var.subdomain_mx_records
  additional_cname_records = var.additional_cname_records

  # Docs subdomain (GitHub Pages)
  docs_cname = var.docs_cname

  # Demo app (examples/support_inbox) — end-to-end product testing:
  # its agents post telemetry to this platform's /v1/traces
  enable_demo_app           = var.enable_demo_app
  demo_app_image            = var.demo_app_image
  demo_telemetry_endpoint   = var.demo_telemetry_endpoint
  demo_activeagents_api_key = var.demo_activeagents_api_key
  demo_ai_provider          = var.demo_ai_provider

  # Public signup protection: Cloud Armor in front of the load balancer and
  # Cloudflare Turnstile on the forms (docs/features/human-check.md).
  # Values in security.auto.tfvars.
  enable_security_policy = var.enable_security_policy
  blocked_source_ranges  = var.blocked_source_ranges
  signup_rate_limit      = var.signup_rate_limit
  enable_turnstile       = var.enable_turnstile
  turnstile_site_key     = var.turnstile_site_key

  # Sign in with GitHub, through this environment's GitHub App, and Sign in
  # with Google, through its OAuth client
  enable_github_sign_in = var.enable_github_sign_in
  enable_google_sign_in = var.enable_google_sign_in

  # GitHub App repository access, encryption keys and recordings storage.
  # Each flag stays off until docs/infrastructure/gcp-cicd-setup.md says to
  # turn it on.
  enable_github_app                    = var.enable_github_app
  github_app_id                        = var.github_app_id
  github_app_slug                      = var.github_app_slug
  enable_active_record_encryption_keys = var.enable_active_record_encryption_keys
  enable_recordings_storage            = var.enable_recordings_storage
}
