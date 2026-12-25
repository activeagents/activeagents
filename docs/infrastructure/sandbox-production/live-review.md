# Cloud capacity review

Branch `codex/sandbox-idle-costs` · [Issue, milestone, PR status and rollout](README.md)

## Live inventory before changes

The CLI and application credentials both authenticated. Production and staging use the same billing account. Before the rollout the production app had no Incus VPC peering, host or enabled checkout runtime. The two persistent sandbox Cloud Run services pointed to a placeholder image with zero minimum instances.

| Resource | Production | Staging |
| --- | --- | --- |
| Cloud Run web | 2 vCPU, 2 GiB, min 1, max 20 | 2 vCPU, 2 GiB, min 0, max 5 |
| Solid Queue | 2 vCPU, 2 GiB, min and max 1 | 2 vCPU, 2 GiB, min and max 1 |
| Cloud SQL | Regional db-custom-2-4096 | Zonal db-f1-micro |
| VPC connector | 2–3 e2-micro | 2–3 e2-micro, plus 2–3 e2-micro in the staging sandbox project |
| Incus | No dedicated project visible | Running n2-standard-4, 100 GB SSD |

The [staging Cloud Run execution](https://console.cloud.google.com/run/jobs/executions/details/us-central1/activeagents-staging-migrate-bn79z?project=active-agents-platform) ran `incus:preflight`. It connected successfully and reported a compatible image with boot spec 1, checkout and code-session support, and zero sandboxes at that moment. It created no container. The installed VM startup script predates the new initialization guard. Verify the daemon, certificates and image after its next start.

## Monthly comparison

Approximate USD at 730 hours of idle time in us-central1, using list prices. This is a sizing estimate. Actual bills depend on discounts, free tiers, background requests, release testing, IP addresses, taxes and traffic.

| Proposed change | Monthly delta |
| --- | ---: |
| Stop the staging n2-standard-4, retaining its disk | −$141.79 |
| Reduce two continuously allocated workers from 2 CPUs to 1 each | −$94.61 |
| Remove one idle 2 CPU, 2 GiB web minimum | −$26.28 |
| Add an always-on e2-standard-4 for production | +$97.84 |
| Add 100 GiB of production SSD | +$17.00 |
| Net for these changes | **−$147.84** |

The [VM rates](https://cloud.google.com/products/compute/pricing/general-purpose) are $0.194236 and $0.13402284 per hour. [SSD pricing](https://cloud.google.com/compute/disks-image-pricing) is about $0.17 per GiB-month. [Cloud Run](https://cloud.google.com/run/pricing) bills $0.000018 per instance-based vCPU-second and $0.0000025 per idle request-based minimum vCPU-second or GiB-second. Cloud SQL and connector capacity remain unchanged.

## Plan boundaries

The refreshed sandbox-staging plan showed only an in-place power-state change. Both full application refreshes failed on `storage.buckets.get` for the respective recordings bucket. Do not grant access to recording objects for this. Run the full plans through the authorized deployment identity. Separately review the production Artifact Registry change and Pub/Sub subscription creation indicated by the incomplete refresh.

Targeted Cloud Run previews used stored state with refresh disabled, current image digests or tags, and existing staging billing identifiers. They showed two production and three staging updates. These previews are for comparison only. Preserve staging's existing login mode and billing IDs. Apply only freshly reviewed plans, disable new checkouts and drain before stopping staging. The project and host were approved before creation.


## Live verification on 2026-12-25

- Created `activeagents-sandbox-prod` on the platform billing account and enabled the bootstrap APIs. The project and its billing link are managed outside the host Terraform state. The host root added 27 resources. The production networking apply added only the reverse firewall rule and reciprocal peering. The bridge and host routes were accepted. The refreshed production host plan had no changes.
- Verified the restricted profile, disabled IPv6 and server IP certificate. A disposable Ubuntu fixture rejected metadata, private destinations and host management ports. GitHub, RubyGems, package installation and the bridge HTTP response succeeded. Verified the production migration job could authenticate with the three new secret mounts in `activeagents-production-migrate-t2l4z`.
- Staging web stopped accepting new checkouts. Executions `activeagents-staging-migrate-vrg8z` and `activeagents-staging-migrate-bd5kg` both verified zero containers, active sandbox sessions and queued or running coding sessions, before and after updating the worker. Terraform stopped the VM in place. Confirmed `TERMINATED` with the 100 GB boot disk retained and reconciled the released external IP output. Execution is disabled on all three staging components.
- Applied narrow Cloud Run updates using the same images. Both web minimums are zero, both workers have one CPU and 2 GiB with min and max one, and both web health endpoints returned HTTP 200. Staging keeps its existing login settings. Release from the reviewed configuration before making any further platform deployments. The next full plan must refresh the Cloud Run resources and review unrelated drift using the deployment identity.
- Built the private image with boot spec 1 and fingerprint prefix `6d4ca81e97ff`. The deployed production Rails image predates the new Rake tasks, so the operator ran the reviewed Ruby probe with Rails runner through the existing migration job. The job command and deployed image stayed unchanged. [Image verification](https://console.cloud.google.com/run/jobs/executions/details/us-central1/activeagents-production-migrate-l4xp8?project=active-agents-platform) passed with the checkout switch off. [Runtime verification](https://console.cloud.google.com/run/jobs/executions/details/us-central1/activeagents-production-migrate-c5pbs?project=active-agents-platform) passed with the switch on, including the feature check. Both used local Git fixtures with no provider accounts or user repositories and verified cleanup.
- The tests cover the real checkout, manifest, forwarding and bridge paths. They do not exercise a GitHub App installation, a customer Rails app, a paid code session or a live browser. The Incus runtime supports Claude Code. A Codex connection in the dashboard does not add a Codex runner to this image.
- Production web `00021-n22` and worker `00004-kvd` became ready with 100% traffic, the three mounts and execution enabled. The migration job uses the same setting. Staging web `00182-dl9`, worker `00009-lgq` and its migration job have execution disabled. Both service health URLs and `https://activeagents.ai/up` returned 200. The private image reports Claude Code 2.1.352. Cron was active with the cleanup schedule and no test containers remained.

[Issue #276](issue-276-remote-environments.md) covers an optional future machine-backed runtime. Today's production host remains always on.
