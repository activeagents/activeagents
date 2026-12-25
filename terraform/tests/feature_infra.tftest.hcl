# Plans the root module against mock providers, so it runs without GCP
# credentials: terraform init -backend=false && terraform test

mock_provider "google" {}
mock_provider "google-beta" {}
mock_provider "random" {}

variables {
  project_id  = "example-project"
  environment = "staging"
  image       = "us-central1-docker.pkg.dev/example-project/activeagents/activeagents:test"
}

run "defaults_pass_nothing_new_to_cloud_run" {
  command = plan

  assert {
    condition = toset(keys(local.cloud_run_secret_env_vars)) == toset([
      "DB_PASSWORD",
      "RAILS_MASTER_KEY",
      "RESEND_API_KEY",
      "RESEND_AUDIENCE_ID",
      "STRIPE_API_KEY",
      "STRIPE_WEBHOOK_SECRET",
    ])
    error_message = "With every flag off, Cloud Run must read only the secrets it read before."
  }

  assert {
    condition = toset(keys(local.cloud_run_env_vars)) == toset([
      "APP_HOST",
      "DB_HOST",
      "DB_NAME",
      "DB_USER",
      "INCUS_APP_RUNTIME_ENABLED",
      "MAILER_FROM_ADDRESS",
      "RAILS_ENV",
      "RAILS_LOG_TO_STDOUT",
      "RAILS_SERVE_STATIC_FILES",
      "RESEND_NEWSLETTER_AUDIENCE_ID",
      "SKIP_DB_PREPARE",
      "STRIPE_EXPECTED_ACCOUNT_ID",
      "STRIPE_REQUIRE_TEST_MODE",
    ])
    error_message = "With every flag off, Cloud Run must get only the plain variables it got before (staging adds its Stripe guard); Solid Queue's switch is the module's."
  }

  assert {
    condition = alltrue([
      for key in [
        "github-app-client-id",
        "github-app-client-secret",
        "github-app-private-key",
        "github-app-webhook-secret",
        "google-oauth-client-id",
        "google-oauth-client-secret",
        "active-record-encryption-primary-key",
        "active-record-encryption-deterministic-key",
        "active-record-encryption-key-derivation-salt",
      ] : module.secrets.secret_ids[key] == "activeagents-staging-${key}"
    ])
    error_message = "Every new secret must be declared, named activeagents-<env>-<key>."
  }

  assert {
    condition     = length(local.cloud_run_secret_volumes) == 0
    error_message = "With every flag off, Cloud Run must mount no secret volumes."
  }

  assert {
    condition     = output.incus_host == null && output.incus_host_peering == null
    error_message = "With every flag off, the app must get no Incus host and the VPC must peer with nothing."
  }
}

# -- Incus sandbox backend --------------------------------------------------

run "incus_backend_passes_the_host_and_mounts_its_credentials" {
  command = plan

  variables {
    enable_incus_backend = true
    incus_api_url        = "https://10.10.0.2:8443"
    incus_secret_project = "123456789012"
    incus_host_network   = "projects/activeagents-staging/global/networks/sandbox-network"
    incus_host_ranges    = ["10.10.0.0/24", "10.100.0.0/24"]
  }

  assert {
    condition = alltrue([
      local.cloud_run_env_vars["SANDBOX_BACKEND"] == "incus",
      local.cloud_run_env_vars["INCUS_HOST"] == "https://10.10.0.2:8443",
      local.cloud_run_env_vars["INCUS_PROJECT"] == "agent-sandboxes",
      local.cloud_run_env_vars["INCUS_CERT_PATH"] == "/secrets/incus-client-cert/client.crt",
      local.cloud_run_env_vars["INCUS_KEY_PATH"] == "/secrets/incus-client-key/client.key",
      local.cloud_run_env_vars["INCUS_SERVER_CA_PATH"] == "/secrets/incus-server-cert/server.crt",
    ])
    error_message = "The backend flag must pass SANDBOX_BACKEND, INCUS_HOST, INCUS_PROJECT and the mounted client certificate, key and server certificate paths."
  }

  assert {
    condition = local.cloud_run_secret_volumes == tomap({
      incus-client-cert = {
        secret     = "projects/123456789012/secrets/incus-client-cert-staging"
        mount_path = "/secrets/incus-client-cert"
        file       = "client.crt"
      }
      incus-client-key = {
        secret     = "projects/123456789012/secrets/incus-client-key-staging"
        mount_path = "/secrets/incus-client-key"
        file       = "client.key"
      }
      incus-server-cert = {
        secret     = "projects/123456789012/secrets/incus-server-cert-staging"
        mount_path = "/secrets/incus-server-cert"
        file       = "server.crt"
      }
    })
    error_message = "The client certificate, key and server certificate must be mounted from the secrets the host publishes, in the project that holds them."
  }

  assert {
    condition = alltrue([
      for name in ["INCUS_CERT_PATH", "INCUS_KEY_PATH", "INCUS_SERVER_CA_PATH"] :
      contains([for volume in values(local.cloud_run_secret_volumes) : "${volume.mount_path}/${volume.file}"], local.cloud_run_env_vars[name])
    ])
    error_message = "Every INCUS_*_PATH must name a file that is mounted."
  }

  assert {
    condition = toset(keys(local.cloud_run_secret_env_vars)) == toset([
      "DB_PASSWORD",
      "RAILS_MASTER_KEY",
      "RESEND_API_KEY",
      "RESEND_AUDIENCE_ID",
      "STRIPE_API_KEY",
      "STRIPE_WEBHOOK_SECRET",
    ])
    error_message = "The certificate and key are files, not secret variables."
  }

  assert {
    condition     = length([for name in keys(local.cloud_run_env_vars) : name if startswith(name, "CLAUDE_CODE_")]) == 0
    error_message = "The backend flag must not turn on Claude Code sign-in."
  }

  assert {
    condition     = output.incus_host == "https://10.10.0.2:8443" && output.incus_host_peering == "activeagents-staging-incus-host"
    error_message = "The backend flag must peer with the host's VPC when it is named."
  }
}

run "incus_secrets_default_to_this_project" {
  command = plan

  variables {
    enable_incus_backend = true
    incus_api_url        = "https://10.10.0.2:8443"
  }

  assert {
    condition = alltrue([
      local.cloud_run_secret_volumes["incus-client-cert"].secret == "incus-client-cert-staging",
      local.cloud_run_secret_volumes["incus-client-key"].secret == "incus-client-key-staging",
      local.cloud_run_secret_volumes["incus-server-cert"].secret == "incus-server-cert-staging",
    ])
    error_message = "Without incus_secret_project the secrets must be read from this project."
  }

  assert {
    condition     = output.incus_host_peering == null
    error_message = "Without incus_host_network the VPC must peer with nothing."
  }
}

run "incus_host_network_waits_for_the_backend_flag" {
  command = plan

  variables {
    incus_api_url      = "https://10.10.0.2:8443"
    incus_host_network = "projects/activeagents-staging/global/networks/sandbox-network"
    incus_host_ranges  = ["10.10.0.0/24", "10.100.0.0/24"]
  }

  assert {
    condition     = output.incus_host_peering == null && length(local.cloud_run_secret_volumes) == 0
    error_message = "Naming the host's VPC must change nothing while enable_incus_backend is off."
  }

  assert {
    condition     = length([for name in keys(local.cloud_run_env_vars) : name if startswith(name, "INCUS_") && name != "INCUS_APP_RUNTIME_ENABLED"]) == 0
    error_message = "The app must get no Incus host while enable_incus_backend is off."
  }
}

run "incus_backend_needs_its_url" {
  command = plan

  variables {
    enable_incus_backend = true
  }

  expect_failures = [output.incus_host]
}

run "incus_api_url_must_be_https" {
  command = plan

  variables {
    incus_api_url = "http://10.10.0.2:8443"
  }

  expect_failures = [var.incus_api_url]
}

run "incus_api_url_must_not_be_a_socket" {
  command = plan

  variables {
    incus_api_url = "unix:///var/lib/incus/unix.socket"
  }

  expect_failures = [var.incus_api_url]
}

run "incus_host_network_must_be_a_vpc" {
  command = plan

  variables {
    incus_host_network = "sandbox-network"
  }

  expect_failures = [var.incus_host_network]
}

# -- Claude Code in sandboxes -----------------------------------------------

run "claude_code_switches_pass_only_when_on" {
  command = plan

  variables {
    claude_code_auth                 = "sandbox_login"
    claude_code_hosted_login_enabled = true
  }

  assert {
    condition = alltrue([
      local.cloud_run_env_vars["CLAUDE_CODE_AUTH"] == "sandbox_login",
      local.cloud_run_env_vars["CLAUDE_CODE_HOSTED_LOGIN_ENABLED"] == "true",
    ])
    error_message = "Each Claude Code switch must reach the app once it is on."
  }

  assert {
    condition     = !contains(keys(local.cloud_run_env_vars), "SANDBOX_BACKEND") && length(local.cloud_run_secret_volumes) == 0
    error_message = "The Claude Code switches must not point the app at an Incus host."
  }
}

run "claude_code_auth_is_api_key_or_sandbox_login" {
  command = plan

  variables {
    claude_code_auth = "oauth"
  }

  expect_failures = [var.claude_code_auth]
}

# -- The cloud-run module's secret volumes ----------------------------------

run "cloud_run_module_mounts_nothing_by_default" {
  command = plan

  module {
    source = "./modules/cloud-run"
  }

  variables {
    region               = "us-central1"
    service_account      = "activeagents-staging@example-project.iam.gserviceaccount.com"
    vpc_connector_id     = "projects/example-project/locations/us-central1/connectors/activeagents-staging"
    cloud_sql_connection = "example-project:us-central1:activeagents-staging"
  }

  assert {
    condition = alltrue([
      [for volume in google_cloud_run_v2_service.main.template[0].volumes : volume.name] == ["cloudsql"],
      [for mount in google_cloud_run_v2_service.main.template[0].containers[0].volume_mounts : mount.name] == ["cloudsql"],
      [for volume in google_cloud_run_v2_job.migrate.template[0].template[0].volumes : volume.name] == ["cloudsql"],
      [for mount in google_cloud_run_v2_job.migrate.template[0].template[0].containers[0].volume_mounts : mount.name] == ["cloudsql"],
    ])
    error_message = "Without secret_volumes the service and the job must mount only Cloud SQL, as before."
  }
}

run "cloud_run_module_mounts_secret_volumes_in_the_service_and_job" {
  command = plan

  module {
    source = "./modules/cloud-run"
  }

  variables {
    region               = "us-central1"
    service_account      = "activeagents-staging@example-project.iam.gserviceaccount.com"
    vpc_connector_id     = "projects/example-project/locations/us-central1/connectors/activeagents-staging"
    cloud_sql_connection = "example-project:us-central1:activeagents-staging"
    secret_volumes = {
      incus-client-cert = {
        secret     = "projects/123456789012/secrets/incus-client-cert-staging"
        mount_path = "/secrets/incus-client-cert"
        file       = "client.crt"
      }
    }
  }

  assert {
    condition = alltrue([
      for volumes in [
        google_cloud_run_v2_service.main.template[0].volumes,
        google_cloud_run_v2_job.migrate.template[0].template[0].volumes,
      ] :
      [
        for volume in volumes : {
          secret  = volume.secret[0].secret
          path    = volume.secret[0].items[0].path
          version = volume.secret[0].items[0].version
        } if volume.name == "incus-client-cert"
        ] == [{
          secret  = "projects/123456789012/secrets/incus-client-cert-staging"
          path    = "client.crt"
          version = "latest"
      }]
    ])
    error_message = "The service and the job must each mount the secret's latest version under the file name given."
  }

  assert {
    condition = alltrue([
      for mounts in [
        google_cloud_run_v2_service.main.template[0].containers[0].volume_mounts,
        google_cloud_run_v2_job.migrate.template[0].template[0].containers[0].volume_mounts,
      ] :
      [for mount in mounts : "${mount.name}:${mount.mount_path}"] == ["cloudsql:/cloudsql", "incus-client-cert:/secrets/incus-client-cert"]
    ])
    error_message = "The service and the job must each mount the volume at its mount_path, after Cloud SQL."
  }
}

# -- The networking module's peering with an Incus host ---------------------

run "networking_module_peers_with_nothing_by_default" {
  command = plan

  module {
    source = "./modules/networking"
  }

  variables {
    region = "us-central1"
  }

  assert {
    condition     = length(google_compute_network_peering.incus_host) == 0 && length(google_compute_firewall.deny_from_incus_host) == 0
    error_message = "Without incus_host_network the VPC must peer with nothing and add no firewall rule."
  }

  assert {
    condition     = output.vpc_connector_cidr == "10.8.0.0/28"
    error_message = "The connector range is what the Incus host's firewall admits; changing it needs the host's platform_egress_ranges changed too."
  }
}

run "networking_module_peers_with_the_incus_host" {
  command = plan

  module {
    source = "./modules/networking"
  }

  variables {
    region             = "us-central1"
    incus_host_network = "projects/activeagents-staging/global/networks/sandbox-network"
    incus_host_ranges  = ["10.10.0.0/24", "10.100.0.0/24"]
  }

  assert {
    condition = alltrue([
      google_compute_network_peering.incus_host[0].peer_network == "projects/activeagents-staging/global/networks/sandbox-network",
      google_compute_network_peering.incus_host[0].import_custom_routes == true,
      google_compute_network_peering.incus_host[0].export_custom_routes == false,
    ])
    error_message = "The VPC must peer with the host's VPC, import its route to the bridge and export nothing of its own."
  }

  # allow_internal sets no priority, so GCP gives it 1000.
  assert {
    condition = alltrue([
      google_compute_firewall.deny_from_incus_host[0].direction == "INGRESS",
      google_compute_firewall.deny_from_incus_host[0].priority < coalesce(google_compute_firewall.allow_internal.priority, 1000),
      google_compute_firewall.deny_from_incus_host[0].source_ranges == toset(["10.10.0.0/24", "10.100.0.0/24"]),
      [for rule in google_compute_firewall.deny_from_incus_host[0].deny : rule.protocol] == ["all"],
    ])
    error_message = "Connections from the host's ranges must be denied ahead of allow_internal."
  }
}

run "recordings_bucket_is_private_and_scoped" {
  command = plan

  assert {
    condition     = google_storage_bucket.recordings.name == "example-project-recordings-staging"
    error_message = "The bucket name must carry the project and the environment."
  }

  assert {
    condition     = google_storage_bucket.recordings.uniform_bucket_level_access && google_storage_bucket.recordings.public_access_prevention == "enforced"
    error_message = "The recordings bucket must use uniform access and enforce public access prevention."
  }

  assert {
    condition = toset([
      for binding in data.google_iam_policy.recordings.binding : binding.role
    ]) == toset(["roles/storage.objectAdmin", "roles/storage.objectViewer"])
    error_message = "The bucket policy must hold only the app's objectAdmin and the signer's objectViewer bindings."
  }

  assert {
    condition     = google_storage_bucket_iam_policy.recordings.bucket == "example-project-recordings-staging"
    error_message = "The authoritative policy must be set on the recordings bucket."
  }

  assert {
    condition     = google_service_account_iam_member.recordings_signer_token_creator.role == "roles/iam.serviceAccountTokenCreator"
    error_message = "The app must be able to sign as the signer through the IAM Credentials API."
  }

  assert {
    condition     = contains(keys(google_project_service.apis), "storage.googleapis.com") && contains(keys(google_project_service.apis), "iamcredentials.googleapis.com")
    error_message = "Storage and IAM Credentials APIs must be enabled."
  }
}

run "flags_pass_their_variables" {
  command = plan

  variables {
    enable_github_sign_in                = true
    enable_google_sign_in                = true
    enable_github_app                    = true
    github_app_id                        = "123456"
    github_app_slug                      = "activeagents-staging"
    enable_active_record_encryption_keys = true
    enable_recordings_storage            = true
  }

  assert {
    condition = alltrue([
      local.cloud_run_secret_env_vars["GITHUB_APP_CLIENT_ID"] == "activeagents-staging-github-app-client-id",
      local.cloud_run_secret_env_vars["GITHUB_APP_CLIENT_SECRET"] == "activeagents-staging-github-app-client-secret",
      local.cloud_run_secret_env_vars["GOOGLE_CLIENT_ID"] == "activeagents-staging-google-oauth-client-id",
      local.cloud_run_secret_env_vars["GOOGLE_CLIENT_SECRET"] == "activeagents-staging-google-oauth-client-secret",
      local.cloud_run_secret_env_vars["GITHUB_APP_PRIVATE_KEY"] == "activeagents-staging-github-app-private-key",
      local.cloud_run_secret_env_vars["GITHUB_APP_WEBHOOK_SECRET"] == "activeagents-staging-github-app-webhook-secret",
      local.cloud_run_secret_env_vars["ACTIVE_RECORD_ENCRYPTION_PRIMARY_KEY"] == "activeagents-staging-active-record-encryption-primary-key",
      local.cloud_run_secret_env_vars["ACTIVE_RECORD_ENCRYPTION_DETERMINISTIC_KEY"] == "activeagents-staging-active-record-encryption-deterministic-key",
      local.cloud_run_secret_env_vars["ACTIVE_RECORD_ENCRYPTION_KEY_DERIVATION_SALT"] == "activeagents-staging-active-record-encryption-key-derivation-salt",
    ])
    error_message = "Each flag must map its secrets to the variable names the app reads."
  }

  assert {
    condition = alltrue([
      local.cloud_run_env_vars["GITHUB_APP_ID"] == "123456",
      local.cloud_run_env_vars["GITHUB_APP_SLUG"] == "activeagents-staging",
      local.cloud_run_env_vars["RECORDINGS_BUCKET"] == "example-project-recordings-staging",
    ])
    error_message = "The App ID, slug and bucket must reach the app as plain variables."
  }

  assert {
    condition     = output.github_app_install_url == "https://github.com/apps/activeagents-staging/installations/new"
    error_message = "The install URL must use the App's slug."
  }
}

run "google_sign_in_passes_only_its_own_secrets" {
  command = plan

  variables {
    enable_google_sign_in = true
  }

  assert {
    condition = toset(keys(local.cloud_run_secret_env_vars)) == toset([
      "DB_PASSWORD",
      "RAILS_MASTER_KEY",
      "RESEND_API_KEY",
      "RESEND_AUDIENCE_ID",
      "STRIPE_API_KEY",
      "STRIPE_WEBHOOK_SECRET",
      "GOOGLE_CLIENT_ID",
      "GOOGLE_CLIENT_SECRET",
    ])
    error_message = "Sign in with Google must add exactly GOOGLE_CLIENT_ID and GOOGLE_CLIENT_SECRET, and no GitHub secret."
  }
}

run "encryption_keys_stay_off_unless_asked" {
  command = plan

  variables {
    enable_github_app = true
    github_app_id     = "123456"
    github_app_slug   = "activeagents-staging"
  }

  assert {
    condition     = length([for name in keys(local.cloud_run_secret_env_vars) : name if startswith(name, "ACTIVE_RECORD_ENCRYPTION_")]) == 0
    error_message = "Turning on the GitHub App must not pass the encryption keys."
  }
}

run "github_app_needs_its_id_and_slug" {
  command = plan

  variables {
    enable_github_app = true
  }

  expect_failures = [output.github_app_install_url]
}

run "github_app_id_must_be_numeric" {
  command = plan

  variables {
    github_app_id = "Iv1.abc123"
  }

  expect_failures = [var.github_app_id]
}

# -- Public signup protection (docs/features/human-check.md) -----------------

run "turnstile_passes_its_keys_when_on" {
  command = plan

  variables {
    enable_turnstile   = true
    turnstile_site_key = "0x4AAAAAAAexample"
  }

  assert {
    condition = alltrue([
      local.cloud_run_env_vars["TURNSTILE_SITE_KEY"] == "0x4AAAAAAAexample",
      local.cloud_run_secret_env_vars["TURNSTILE_SECRET_KEY"] == "activeagents-staging-turnstile-secret-key",
      output.turnstile_site_key == "0x4AAAAAAAexample",
    ])
    error_message = "enable_turnstile must pass the site key as a plain variable and the secret key from Secret Manager."
  }
}

run "turnstile_needs_its_site_key" {
  command = plan

  variables {
    enable_turnstile = true
  }

  expect_failures = [output.turnstile_site_key]
}

run "blocked_source_ranges_must_be_cidrs" {
  command = plan

  variables {
    blocked_source_ranges = ["203.0.113.7"]
  }

  expect_failures = [var.blocked_source_ranges]
}

run "security_policy_needs_the_load_balancer" {
  command = plan

  variables {
    enable_security_policy = true
  }

  expect_failures = [output.security_policy]
}

run "security_policy_reaches_the_load_balancer" {
  command = plan

  variables {
    enable_load_balancer   = true
    enable_security_policy = true
    blocked_source_ranges  = ["203.0.113.7/32"]
  }

  assert {
    condition     = output.security_policy == "activeagents-staging-policy"
    error_message = "With the load balancer on, the flag must create the environment's policy."
  }
}

run "load_balancer_module_has_no_policy_by_default" {
  command = plan

  module {
    source = "./modules/load-balancer"
  }

  variables {
    project_id             = "example-project"
    region                 = "us-central1"
    name                   = "activeagents-staging"
    cloud_run_service_name = "activeagents-staging"
  }

  assert {
    condition     = length(google_compute_security_policy.default) == 0 && output.security_policy_name == null
    error_message = "Without enable_security_policy the module must create no Cloud Armor policy."
  }
}

run "load_balancer_module_blocks_ranges_and_rate_limits_signups" {
  command = plan

  module {
    source = "./modules/load-balancer"
  }

  variables {
    project_id             = "example-project"
    region                 = "us-central1"
    name                   = "activeagents-staging"
    cloud_run_service_name = "activeagents-staging"
    enable_security_policy = true
    # Eleven ranges: Cloud Armor takes ten per rule, so this needs two
    blocked_source_ranges = [
      "203.0.113.1/32", "203.0.113.2/32", "203.0.113.3/32", "203.0.113.4/32",
      "203.0.113.5/32", "203.0.113.6/32", "203.0.113.7/32", "203.0.113.8/32",
      "203.0.113.9/32", "203.0.113.10/32", "2001:db8::/32",
    ]
    signup_rate_limit = {
      count            = 5
      interval_sec     = 30
      ban_duration_sec = 120
    }
  }

  assert {
    condition = sort([
      for rule in google_compute_security_policy.default[0].rule :
      "${rule.priority}:${length(rule.match[0].config[0].src_ip_ranges)}" if rule.action == "deny(403)"
    ]) == tolist(["1000:10", "1001:1"])
    error_message = "Blocked ranges must become deny rules of at most ten ranges each, from priority 1000."
  }

  assert {
    condition = alltrue([
      for rule in google_compute_security_policy.default[0].rule : alltrue([
        rule.priority == 2000,
        rule.match[0].expr[0].expression == "request.method == 'POST' && (request.path == '/registration' || request.path == '/newsletter_subscription')",
        rule.rate_limit_options[0].enforce_on_key == "IP",
        rule.rate_limit_options[0].exceed_action == "deny(429)",
        rule.rate_limit_options[0].ban_duration_sec == 120,
        rule.rate_limit_options[0].rate_limit_threshold[0].count == 5,
        rule.rate_limit_options[0].rate_limit_threshold[0].interval_sec == 30,
      ]) if rule.action == "rate_based_ban"
    ]) && length([for rule in google_compute_security_policy.default[0].rule : rule if rule.action == "rate_based_ban"]) == 1
    error_message = "One rate-based ban rule must cover POSTs to the signup paths, keyed by address, with the configured threshold and ban."
  }

  assert {
    condition = length([
      for rule in google_compute_security_policy.default[0].rule : rule
      if rule.action == "allow" && rule.priority == 2147483647
    ]) == 1 && output.security_policy_name == "activeagents-staging-policy"
    error_message = "Everything else must stay allowed by the default rule, and the module must name the policy."
  }
}

# -- Where the public hostnames resolve -------------------------------------
# Mock providers leave a load balancer's reserved address unknown at plan,
# and the record counts depend on it, so these runs leave the load balancer
# off and the dns module run below covers the records with known addresses.

run "public_lb_ip_moves_the_public_hostnames" {
  command = plan

  variables {
    enable_load_balancer = false
    enable_dns           = true
    public_lb_ip         = "203.0.113.10"
  }

  # A run sees a child module's outputs, not its resources; the dns module
  # run below checks the records themselves.
  assert {
    condition = alltrue([
      module.dns[0].apex_ip == "203.0.113.10",
      module.dns[0].api_ip == "203.0.113.10",
      module.dns[0].staging_ip == null,
      output.public_lb_ip == "203.0.113.10",
    ])
    error_message = "public_lb_ip must become the apex and api addresses, and the staging subdomain must never follow it."
  }
}

run "without_public_lb_ip_the_apex_follows_this_environment" {
  command = plan

  variables {
    enable_load_balancer = false
    enable_dns           = true
    enable_apex_domain   = true
    framer_ips           = ["31.43.160.6"]
  }

  assert {
    condition     = output.public_lb_ip == null && module.dns[0].apex_ip == null && module.dns[0].api_ip == null
    error_message = "With no load balancer and no public_lb_ip, the apex must stay where it was (Framer), as before."
  }
}

run "public_lb_ip_must_be_an_ipv4_address" {
  command = plan

  variables {
    public_lb_ip = "production"
  }

  expect_failures = [var.public_lb_ip]
}

run "dns_module_keeps_staging_while_the_apex_moves" {
  command = plan

  module {
    source = "./modules/dns"
  }

  variables {
    domain        = "activeagents.ai"
    staging_ip    = "198.51.100.7"
    production_ip = "203.0.113.10"
    api_ip        = "203.0.113.10"
    framer_ips    = ["31.43.160.6"]
  }

  assert {
    condition = alltrue([
      contains(google_dns_record_set.staging[0].rrdatas, "198.51.100.7"),
      contains(google_dns_record_set.production[0].rrdatas, "203.0.113.10"),
      contains(google_dns_record_set.api[0].rrdatas, "203.0.113.10"),
      contains(google_dns_record_set.www.rrdatas, "activeagents.ai."),
      length(google_dns_record_set.framer_apex) == 0,
    ])
    error_message = "The staging subdomain must keep its own address while the apex, api and www point at the other load balancer, and Framer must drop out."
  }
}

# -- The load-balancer module's shared certificates -------------------------

run "load_balancer_module_serves_shared_certificates" {
  command = plan

  module {
    source = "./modules/load-balancer"
  }

  variables {
    region                 = "us-central1"
    name                   = "activeagents-production"
    cloud_run_service_name = "activeagents-production"
    existing_ssl_cert_name = "activeagents-all-domains-cert"
    additional_existing_ssl_cert_names = [
      "activeagents-staging-extra-api-activeagents-ai",
      "activeagents-staging-extra-activeagent-dev",
    ]
  }

  assert {
    condition     = length(google_compute_target_https_proxy.default) == 1 && length(google_compute_target_https_proxy.default[0].ssl_certificates) == 3
    error_message = "The HTTPS proxy must serve the existing certificate and every shared one."
  }

  assert {
    condition     = length(google_compute_managed_ssl_certificate.default) == 0 && length(google_compute_managed_ssl_certificate.extra) == 0
    error_message = "Shared certificates are read, never issued."
  }

  assert {
    condition = tolist(output.ssl_certificate_names) == tolist([
      "activeagents-all-domains-cert",
      "activeagents-staging-extra-api-activeagents-ai",
      "activeagents-staging-extra-activeagent-dev",
    ])
    error_message = "The output must name every certificate the proxy serves."
  }

  assert {
    condition     = length(google_compute_global_forwarding_rule.https) == 1 && length(google_compute_global_forwarding_rule.http_redirect) == 1 && length(google_compute_global_forwarding_rule.http_direct) == 0
    error_message = "With certificates, the load balancer must serve HTTPS and redirect HTTP."
  }
}

run "load_balancer_module_shared_certificates_alone_enable_https" {
  command = plan

  module {
    source = "./modules/load-balancer"
  }

  variables {
    region                             = "us-central1"
    name                               = "activeagents-production"
    cloud_run_service_name             = "activeagents-production"
    additional_existing_ssl_cert_names = ["activeagents-all-domains-cert"]
  }

  assert {
    condition     = length(google_compute_target_https_proxy.default) == 1 && output.uses_https
    error_message = "A shared certificate on its own must still turn HTTPS on."
  }
}

# -- Pro price IDs outside staging -------------------------------------------

run "production_pro_price_ids_reach_the_app" {
  command = plan

  variables {
    environment = "production"
    stripe_pro_price_ids = {
      monthly = "price_monthly123"
      annual  = "price_annual456"
    }
  }

  assert {
    condition = alltrue([
      local.cloud_run_env_vars["STRIPE_PRO_MONTHLY_PRICE_ID"] == "price_monthly123",
      local.cloud_run_env_vars["STRIPE_PRO_ANNUAL_PRICE_ID"] == "price_annual456",
      !contains(keys(local.cloud_run_env_vars), "STRIPE_REQUIRE_TEST_MODE"),
      !contains(keys(local.cloud_run_env_vars), "STRIPE_EXPECTED_ACCOUNT_ID"),
    ])
    error_message = "Production must get its live price IDs and never the staging test-mode guard."
  }
}

run "pro_price_ids_are_ignored_on_staging" {
  command = plan

  variables {
    stripe_pro_price_ids = {
      monthly = "price_monthly123"
    }
  }

  assert {
    condition     = !contains(keys(local.cloud_run_env_vars), "STRIPE_PRO_MONTHLY_PRICE_ID")
    error_message = "Staging's price IDs come from staging_stripe only."
  }
}

run "pro_price_ids_must_be_stripe_price_ids" {
  command = plan

  variables {
    stripe_pro_price_ids = {
      monthly = "prod_123"
    }
  }

  expect_failures = [var.stripe_pro_price_ids]
}

# -- Background jobs service ------------------------------------------------

run "jobs_run_in_their_own_service_by_default" {
  command = plan

  module {
    source = "./modules/cloud-run"
  }

  variables {
    region               = "us-central1"
    service_account      = "activeagents-staging@example-project.iam.gserviceaccount.com"
    vpc_connector_id     = "projects/example-project/locations/us-central1/connectors/activeagents-staging"
    cloud_sql_connection = "example-project:us-central1:activeagents-staging"
    env_vars             = { RAILS_ENV = "production" }
    cpu                  = "2"
    memory               = "2Gi"
  }

  assert {
    condition     = length(google_cloud_run_v2_service.jobs) == 1 && google_cloud_run_v2_service.jobs[0].name == "activeagents-staging-jobs"
    error_message = "By default the module creates activeagents-<env>-jobs."
  }

  assert {
    condition     = google_cloud_run_v2_service.jobs[0].ingress == "INGRESS_TRAFFIC_INTERNAL_ONLY"
    error_message = "The jobs service takes no public traffic."
  }

  assert {
    condition = (
      google_cloud_run_v2_service.jobs[0].template[0].containers[0].resources[0].cpu_idle == false &&
      google_cloud_run_v2_service.main.template[0].containers[0].resources[0].cpu_idle == true
    )
    error_message = "The jobs service keeps its CPU allocated; the web service keeps request-based billing."
  }

  assert {
    condition = (
      google_cloud_run_v2_service.jobs[0].template[0].scaling[0].min_instance_count == 1 &&
      google_cloud_run_v2_service.jobs[0].template[0].scaling[0].max_instance_count == 1
    )
    error_message = "The jobs service runs a fixed count of instances."
  }

  assert {
    condition = (
      google_cloud_run_v2_service.jobs[0].template[0].containers[0].resources[0].limits["cpu"] == "2" &&
      google_cloud_run_v2_service.jobs[0].template[0].containers[0].resources[0].limits["memory"] == "2Gi"
    )
    error_message = "Without jobs_cpu and jobs_memory the jobs service takes the web service's sizes."
  }

  assert {
    condition = (
      local.jobs_env_vars["SOLID_QUEUE_IN_PUMA"] == "true" &&
      local.jobs_env_vars["JOB_CONCURRENCY"] == "1" &&
      local.jobs_env_vars["RAILS_ENV"] == "production" &&
      !contains(keys(local.web_env_vars), "SOLID_QUEUE_IN_PUMA")
    )
    error_message = "Solid Queue runs in the jobs service and not in the web instances."
  }
}

run "jobs_instances_zero_puts_solid_queue_back_in_the_web_instances" {
  command = plan

  module {
    source = "./modules/cloud-run"
  }

  variables {
    region               = "us-central1"
    service_account      = "activeagents-staging@example-project.iam.gserviceaccount.com"
    vpc_connector_id     = "projects/example-project/locations/us-central1/connectors/activeagents-staging"
    cloud_sql_connection = "example-project:us-central1:activeagents-staging"
    jobs_instances       = 0
  }

  assert {
    condition     = length(google_cloud_run_v2_service.jobs) == 0 && output.jobs_service_name == null
    error_message = "With jobs_instances = 0 there is no jobs service."
  }

  assert {
    condition     = local.web_env_vars["SOLID_QUEUE_IN_PUMA"] == "true"
    error_message = "With no jobs service the web instances run Solid Queue, as before."
  }
}

run "root_passes_the_jobs_sizing_through" {
  command = plan

  variables {
    jobs_instances = 0
  }

  assert {
    condition     = output.cloud_run_jobs_service_name == null
    error_message = "jobs_instances = 0 at the root reaches the module."
  }
}

run "idle_web_keeps_a_single_worker" {
  command = plan
  module {
    source = "./modules/cloud-run"
  }

  variables {
    region               = "us-central1"
    service_account      = "activeagents-staging@example-project.iam.gserviceaccount.com"
    vpc_connector_id     = "projects/example-project/locations/us-central1/connectors/activeagents-staging"
    cloud_sql_connection = "example-project:us-central1:activeagents-staging"
    env_vars             = { RAILS_ENV = "production" }
    min_instances        = 0
    cpu                  = "2"
    memory               = "2Gi"
    jobs_cpu             = "1"
    jobs_instances       = 1
  }

  assert {
    condition = (
      google_cloud_run_v2_service.main.template[0].scaling[0].min_instance_count == 0 &&
      google_cloud_run_v2_service.main.template[0].containers[0].resources[0].limits["cpu"] == "2" &&
      google_cloud_run_v2_service.jobs[0].template[0].scaling[0].min_instance_count == 1 &&
      google_cloud_run_v2_service.jobs[0].template[0].containers[0].resources[0].limits["cpu"] == "1" &&
      !google_cloud_run_v2_service.jobs[0].template[0].containers[0].resources[0].cpu_idle &&
      local.jobs_env_vars["SOLID_QUEUE_IN_PUMA"] == "true" &&
      !contains(keys(local.web_env_vars), "SOLID_QUEUE_IN_PUMA")
    )
    error_message = "Web can idle without pausing the queue."
  }
}
