mock_provider "google" {}
mock_provider "google-beta" {}
mock_provider "random" {}

variables {
  project_id = "active-agents-platform"
  image      = "us-central1-docker.pkg.dev/active-agents-platform/activeagents/activeagents:test"
}

run "off_without_host" {
  command = plan
  variables {
    sandbox_mode = "off"
  }
  assert {
    condition     = output.checkout_backend.endpoint == null && module.activeagents.incus_host_peering == null
    error_message = "Initial releases must not require the new host."
  }
}

run "production_probe" {
  command = plan
  variables {
    sandbox_mode = "probe"
  }
  assert {
    condition     = output.checkout_backend.endpoint == "https://10.11.0.2:8443" && module.activeagents.incus_host_peering == "activeagents-production-incus-host"
    error_message = "Probe needs the dedicated private host and reciprocal peering."
  }
}

run "production_enabled" {
  command = plan
  variables {
    sandbox_mode = "enabled"
  }
  assert {
    condition     = output.checkout_backend.mode == "enabled" && output.checkout_backend.endpoint == "https://10.11.0.2:8443" && module.activeagents.incus_host_peering == "activeagents-production-incus-host"
    error_message = "Enabled checkouts need the same private endpoint and peering as the probe."
  }
}

run "invalid_mode" {
  command = plan
  variables {
    sandbox_mode = "on"
  }
  expect_failures = [var.sandbox_mode]
}

# Production adopts pre-existing resources that the mock provider cannot import.
override_resource {
  target = module.activeagents.module.secrets.google_secret_manager_secret.secrets
}
override_resource {
  target = module.activeagents.module.load_balancer[0].google_compute_region_network_endpoint_group.serverless_neg
}
override_resource {
  target = module.activeagents.module.load_balancer[0].google_compute_backend_service.default
}
