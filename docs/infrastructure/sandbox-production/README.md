# Production checkout sandboxes and idle capacity

| Record | Detail |
| --- | --- |
| Issue | Production checkout availability and idle spend. Related egress controls in [#150](https://github.com/activeagents/activeagents/issues/150). |
| Milestone | Production checkout rollout and staging idle-cost reduction |
| Branch | `codex/sandbox-idle-costs`, based on `3733d51` |
| PR | [Infrastructure draft #277](https://github.com/activeagents/activeagents/pull/277). The separate [engine draft #812](https://github.com/activeagents/activeagent/pull/812) changes the workspace UI. |

Production uses the dedicated project `activeagents-sandbox-prod`. The host is running and staging's VM is stopped with its disk retained. See the [live review](live-review.md) for verification, estimates and the remaining platform plan permission issue.

## What changes

The standalone [host root](../../../terraform/environments/sandbox-production/main.tf) has its own GCS state prefix. It provisions one CPU-only e2-standard-4 VM, 100 GB SSD, a separate VPC and host-side peering. It reuses production Cloud Run's connector without another connector. The API uses the private address `10.11.0.2:8443` and mutual TLS. The VM has an ephemeral external IP for outbound access. SSH ingress is through IAP. The bridge uses `10.100.0.0/24`. Only the platform connector range can initiate connections to port 8443 and the container app on 8080. The platform denies reverse connections and the host applies the container egress ACL.

The platform root currently grants both environments' app identities project-wide secret access. Keep the production host and its trust material in a dedicated project, separate from the platform and staging. Grant the production app access only to its three Incus secrets there. The host account publishes versions and writes telemetry. The host root verifies the project number in sandbox.json. The platform root uses that value directly for secret mounts so the app deployment identity needs no sandbox project lookup. The app uses API-key auth for Claude Code. Hosted subscription login stays disabled.

## Rollout

1. Verify the dedicated project exists with billing and service usage enabled. Confirm its ID and number in `terraform/environments/production/sandbox.json`. Commit any changes to that file. The host and platform read it together. Verify the production VPC name, connector range and application service account. A Terraform plan against mocks cannot verify project ownership, IAM, available quotas or actual routes.
2. From the repository root, review the standalone host plan, including the new monthly baseline. The host requires an explicit apply. The normal platform release does not create it.

   ```sh
   root=terraform/environments/sandbox-production
   terraform -chdir="$root" init
   terraform -chdir="$root" plan
   terraform -chdir="$root" apply
   terraform -chdir="$root" output incus_api_url
   ```

3. Confirm first boot finished and all three production secrets have enabled versions. Never print their payloads. Run the [egress checks](../gcp-cicd-setup.md#check-from-a-container) on the dedicated host. Verify the metadata service, private destinations and host addresses are blocked. Keep checkout access off on any failure. Build the checkout image with `scripts/incus/build-production-image.sh` from the reviewed commit. This sends only tracked runtime files over IAP. The first build compiles Ruby versions and can take time.
4. Commit `sandbox_mode = "probe"` in `terraform/environments/production/incus.auto.tfvars`. Deploy the reviewed app including the new Rails tasks via the normal release flow. Confirm both peering directions are ACTIVE, the imported bridge route is present and reverse ingress is denied. The migration job uses the same VPC and mTLS mounts as the application.

   ```sh
   gcloud run jobs execute activeagents-production-migrate --project=active-agents-platform --region=us-central1 --args=incus:verify_image --wait
   ```

   This operator task checks the trusted client, project, restricted profile, boot spec and code-session support. It creates a local Git repository inside a disposable container, checks it out through the normal service, runs Ruby and a Git diff, boots a fixture server from sandbox.yml, verifies a unique response across the bridge and removes the container. No user checkout, application secrets or repository tokens enter the fixture. A missing image, unexpected address, wrong response or failed cleanup fails the job. Investigate failures before proceeding.
5. Commit `sandbox_mode = "enabled"` only after acceptance, release again, then run the command above with `--args=incus:verify_runtime`. From a controlled workspace, verify a permitted sample repository reaches Ready, run one safe coding session, inspect the diff and stop the checkout. Check cleanup. The probe does not verify actual GitHub installations, a customer app boot, browser images, Codex support or provider credentials.
6. To stop new checkouts, return to `probe`. Drain sessions and check the reaper before switching to `off` and stopping the host via its tracked `host.auto.tfvars`. A stopped VM cannot wake itself for a request. Review any plan replacing a VM separately because its image, certificates and active sessions may be lost.

## Idle costs and staging

- Both web services have a minimum of zero. [Cloud Run scales with requests](https://docs.cloud.google.com/run/docs/about-instance-autoscaling), so expect a cold first request. Check for any live service-level minimum and recurring probes.
- Keep a single [always-allocated worker](https://docs.cloud.google.com/run/docs/configuring/billing-settings) per environment for Solid Queue, including trace ingestion and evaluation jobs. With 730 hours per month the new configuration removes 1,460 provisioned worker vCPU-hours across the two environments. Memory remains 2 GiB each. Watch queue age, CPU and trace processing latency. Restore two CPUs if sustained demand requires it.
- Staging is for release testing. Before merging the stop change, drain active sessions. Staging's tracked host flag stops its four-vCPU VM and the separate staging app flag disables checkout execution. The connector, peering and certificate mounts remain. To test a release, commit `host_running = true` for sandbox-staging, reapply the egress ACL for the current external IP, confirm readiness, enable `incus_app_runtime_enabled` in staging, redeploy and run `incus:verify_runtime`. Disable execution and drain before stopping it again. [Stopped VMs retain disk charges](https://docs.cloud.google.com/compute/docs/instances/stop-start-instance).
- Production's four-vCPU host is an additional fixed cost while running. Running it continuously can offset the VM savings from stopping staging. This is a single stateful host. Automatic scale-to-zero requires an independent request handler to start the VM, serialize concurrent starts, check readiness, and stop only after leases, running sessions and queued boots drain. No such wake mechanism is enabled here.
- Review actual billing by SKU for regional Cloud SQL, [VPC connectors](https://docs.cloud.google.com/run/docs/configuring/vpc-connectors), disks, load balancers, and VM runtime. Confirm any consumers of the separate sandbox-staging connector before removing it. See [the estimated deltas](live-review.md#monthly-comparison).

## Verification

Backend-disabled validation passed for all four environments. Terraform 1.10 mock tests passed for the root (40), Incus module (28), production host (1) and production platform (4). The IAM guard, egress and server certificate shell tests passed using GNU coreutils. Five probe tests passed with the real service and stubbed Incus and HTTP in an isolated Ruby harness. The host's pinned Rails bundle was unavailable locally. See [live verification](live-review.md) for the production and staging checks.
