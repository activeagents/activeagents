mock_provider "google" {
  mock_data "google_project" {
    defaults = { number = "446642133925" }
  }
}

run "production_host" {
  command = plan

  assert {
    condition = (
      module.incus_host.instance_name == "incus-host-production" &&
      output.incus_api_url == "https://10.11.0.2:8443" &&
      module.incus_host.client_key_secret == "incus-client-key-production" &&
      module.incus_host.server_cert_secret == "incus-server-cert-production"
    )
    error_message = "Production must have its own host, private endpoint and mTLS secrets."
  }
  assert {
    condition = (
      google_compute_network_peering.platform.export_custom_routes &&
      !google_compute_network_peering.platform.import_custom_routes &&
      google_compute_network_peering.platform.peer_network == "projects/active-agents-platform/global/networks/activeagents-production"
    )
    error_message = "Export the bridge only to the production VPC."
  }
}
