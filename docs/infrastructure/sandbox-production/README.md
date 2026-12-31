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
7. Starting the host again (commit `host_running = true`, apply the host root) gives it another external IP, and the egress ACL's "every address of this host" rule still names the old one. The running production host was created before the startup script learned to refresh the ACL on a later boot, and the module ignores startup-script changes on an existing VM, so reapply the ACL by hand after every start, from the repository root, before returning `sandbox_mode` to `probe` or `enabled`:

   ```sh
   eval "$(terraform -chdir=terraform/environments/sandbox-production output -raw egress_acl_command)"
   ```

   Then repeat the [egress checks](../gcp-cicd-setup.md#check-from-a-container) and `incus:verify_image`. A host created from the module after this change does the refresh itself on each boot; the manual step is still the check that it worked. The same applies to staging's host, whose startup script is older still.

## Client certificate rotation

The app authenticates to the Incus API with a client certificate the host generates once, at first boot, valid for 365 days (`openssl req ... -days 365` in `terraform/modules/incus-host/main.tf`). Nothing renews it. The production host first booted on 2026-12-25, so the certificate in `incus-client-cert-production` expires on or about 2027-12-25; after that the TLS handshake fails and every production checkout and code session fails with it. Read the real date on the host instead of trusting this note, and put a reminder a month ahead of it:

```sh
project=$(jq -er .project terraform/environments/production/sandbox.json)
gcloud compute ssh incus-host-production --project="$project" --zone=us-central1-a --tunnel-through-iap \
  --command='sudo openssl x509 -noout -enddate -in /etc/incus/certs/client.crt'
```

The daemon's own certificate (`incus-server-cert-production`) is issued for ten years and is not part of this. Staging's host has the same 365-day client certificate, dated from its own first boot.

To rotate, with the host running and before the old certificate expires:

1. On the host (the `gcloud compute ssh` line above, without `--command`), create a new pair beside the old one, trust it, and publish both halves. The host's service account may add versions to these two secrets and read none. Never print the key.

   ```sh
   sudo -i
   cd /etc/incus/certs
   stamp=$(date +%Y%m%d)
   (umask 077 && openssl req -x509 -newkey rsa:4096 -keyout "client-$stamp.key" -out "client-$stamp.crt" \
     -days 365 -nodes -subj "/CN=activeagents-client")
   incus config trust add-certificate "client-$stamp.crt" --name "activeagents-$stamp"
   project=$(curl -fsS -H 'Metadata-Flavor: Google' http://169.254.169.254/computeMetadata/v1/project/project-id)
   gcloud secrets versions add incus-client-cert-production --project="$project" --data-file="client-$stamp.crt"
   gcloud secrets versions add incus-client-key-production --project="$project" --data-file="client-$stamp.key"
   ```

   The old certificate stays trusted, so nothing breaks while the two secrets are briefly out of step with each other.
2. Run `incus:verify_image` (rollout step 4) from the migrate job. A new execution mounts the latest versions, so a pass proves the new pair works. Cloud Run mounts both secrets at `latest`; if the web or worker service still presents the old certificate afterwards, release (or redeploy the current image) so both start new instances.
3. Once the app works on the new pair, remove the old entry on the host (`incus config trust list`, then `incus config trust remove <fingerprint of the old one>`), disable the superseded secret versions, and replace `client.crt` and `client.key` with the new files so the date check above reads the current certificate. Record the new expiry date here.

Not verified by reading the code: that the installed Incus version refuses an expired trusted client certificate. Assume it does.

## Full plans before merging

Live infrastructure is ahead of `main`: the settings in this branch were applied by hand in narrow steps. Merging runs `deploy-staging.yml` (every push to `main`), `deploy-sandbox-staging.yml` (this branch touches its paths) and, at the next release, `deploy-production.yml`. Each plans and then applies in the same job with `-auto-approve`, and the `staging` and `production` GitHub environments have no required reviewers, so nothing shows a person the plan before it is applied. No full plan of the staging or production root has been reviewed yet: the operator's own credentials could not refresh the recordings buckets (`storage.buckets.get`), and only targeted Cloud Run previews were read.

Run both full plans with the deployment identity, from this branch, before merging. `plan_only` stops each workflow after the plan: it applies nothing, runs no migration, and on staging builds and pushes no image.

```sh
gh workflow run deploy-staging.yml    --ref codex/sandbox-idle-costs -f plan_only=true
gh workflow run deploy-production.yml --ref codex/sandbox-idle-costs -f plan_only=true
```

The run summary lists every resource the plan touches and the "Terraform Plan" step has the full diff. The sandbox-staging plan is already in the summary of the "Deploy Sandbox Staging" check on the pull request. The production host root is applied only by hand; `terraform -chdir=terraform/environments/sandbox-production plan` should report no changes.

What to expect, and what to stop on:

| In the plan | Meaning |
| --- | --- |
| The three Cloud Run resources of the environment (web, `-jobs`, `-migrate`) updated in place with only the image changing | Expected. A `plan_only` run on staging plans the tag of a commit that was not built. |
| Any other change to those three: minimum instances, CPU, memory, an `INCUS_*` or `CLAUDE_CODE_*` variable, a secret mount, a variable or mount that would be removed | Stop. Either the hand-applied state differs from these files or something was set by hand that the files do not carry. Put the wanted value in the tfvars first; an apply overwrites everything else. The files say: web minimum 0 and 2 vCPU / 2 GiB in both; jobs 1 vCPU / 2 GiB, one instance, in both; `INCUS_APP_RUNTIME_ENABLED` `false` on staging and `true` on production; three Incus secret mounts on each. |
| `google_artifact_registry_repository.activeagents` changed (production) | Most likely the label: the staging and production roots both declare the one `activeagents` repository in the shared project and differ only in its `environment` label, so each root's apply flips it back. Harmless if the label is the only difference. Anything else, in particular a replacement, must not be applied: the repository holds every deployable image. |
| `google_pubsub_subscription.sandbox_events` created (`sandbox-events-processor-production`) | The only subscription these files declare (`terraform/modules/sandbox`); the partial refresh suggests production never got it. Creating it is harmless (no publisher, no charge while empty). If the plan also wants to create its topic or other sandbox-module resources, find out why they are missing before applying. |
| The peering `activeagents-production-incus-host` or the firewall rule `activeagents-production-deny-from-incus-host` created, replaced or destroyed | Stop. Both exist and were applied from this branch; they should show no change. |
| `sandbox-staging`: only `incus-host-staging` in place (`desired_status`), or no change | Expected. The workflow refuses a plan that replaces or destroys the host. |
| Anything destroyed or replaced, in either root: Cloud SQL, the load balancer, certificates, DNS records, secrets, the VPC connector | Stop and read it. Nothing in this branch asks for it. |

If a plan cannot run from the branch (for example the identity federation only trusts `main`), do not merge on the strength of the mock tests: they prove the wiring of the files, not the state of the project. Merge at a moment when you can watch the staging apply, and release to production only after reading the staging one.

To make this a standing gate rather than a habit, add required reviewers to the `production` environment in the repository settings and split the deploy job into a plan job and an apply job that carries the environment, so the approval is asked after the plan exists. That is not done here.

## Idle costs and staging

- Both web services have a minimum of zero. [Cloud Run scales with requests](https://docs.cloud.google.com/run/docs/about-instance-autoscaling), so expect a cold first request. Check for any live service-level minimum and recurring probes.
- Keep a single [always-allocated worker](https://docs.cloud.google.com/run/docs/configuring/billing-settings) per environment for Solid Queue, including trace ingestion and evaluation jobs. With 730 hours per month the new configuration removes 1,460 provisioned worker vCPU-hours across the two environments. Memory remains 2 GiB each. Watch queue age, CPU and trace processing latency. Restore two CPUs if sustained demand requires it.
- Staging is for release testing. Before merging the stop change, drain active sessions. Staging's tracked host flag stops its four-vCPU VM and the separate staging app flag disables checkout execution. The connector, peering and certificate mounts remain. To test a release, commit `host_running = true` for sandbox-staging, reapply the egress ACL for the current external IP, confirm readiness, enable `incus_app_runtime_enabled` in staging, redeploy and run `incus:verify_runtime`. Disable execution and drain before stopping it again. [Stopped VMs retain disk charges](https://docs.cloud.google.com/compute/docs/instances/stop-start-instance).
- Production's four-vCPU host is an additional fixed cost while running. Running it continuously can offset the VM savings from stopping staging. This is a single stateful host. Automatic scale-to-zero requires an independent request handler to start the VM, serialize concurrent starts, check readiness, and stop only after leases, running sessions and queued boots drain. No such wake mechanism is enabled here.
- Review actual billing by SKU for regional Cloud SQL, [VPC connectors](https://docs.cloud.google.com/run/docs/configuring/vpc-connectors), disks, load balancers, and VM runtime. Confirm any consumers of the separate sandbox-staging connector before removing it. See [the estimated deltas](live-review.md#monthly-comparison).

## Verification

Backend-disabled validation passed for all four environments. Terraform 1.10 mock tests passed for the root (40), Incus module (28), production host (1) and production platform (4). They run against mock providers and say nothing about the live projects; see [Full plans before merging](#full-plans-before-merging). The IAM guard, egress and server certificate shell tests passed using GNU coreutils. Five probe tests passed with the real service and stubbed Incus and HTTP in an isolated Ruby harness. The host's pinned Rails bundle was unavailable locally. See [live verification](live-review.md) for the production and staging checks.
