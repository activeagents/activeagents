# Cloud capacity review

Branch `codex/sandbox-idle-costs` · [Issue, milestone, PR status and rollout](README.md)

## Live inventory before changes

The CLI and application credentials both authenticated. Production and staging use the same billing account. The production app has no Incus VPC peering, host or enabled checkout runtime. The two persistent sandbox Cloud Run services point to a placeholder image with zero minimum instances.

| Resource | Production | Staging |
| --- | --- | --- |
| Cloud Run web | 2 vCPU, 2 GiB, min 1, max 20 | 2 vCPU, 2 GiB, min 0, max 5 |
| Solid Queue | 2 vCPU, 2 GiB, min and max 1 | 2 vCPU, 2 GiB, min and max 1 |
| Cloud SQL | Regional db-custom-2-4096 | Zonal db-f1-micro |
| VPC connector | 2–3 e2-micro | 2–3 e2-micro, plus 2–3 e2-micro in the staging sandbox project |
| Incus | No dedicated project visible | Running n2-standard-4, 100 GB SSD |

The [staging Cloud Run execution](https://console.cloud.google.com/run/jobs/executions/details/us-central1/activeagents-staging-migrate-bn79z?project=active-agents-platform) ran `incus:preflight`. It connected successfully and reported a compatible image with boot spec 1, checkout and code-session support, and zero sandboxes at that moment. It created no container. Recheck before stopping the VM. The installed VM startup script predates the new initialization guard. Verify the daemon, certificates and image after its next start.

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

Targeted Cloud Run previews used stored state with refresh disabled, current image digests or tags, and existing staging billing identifiers. They showed two production and three staging updates. These previews are for comparison only. Preserve staging's existing login mode and billing IDs. Apply only freshly reviewed plans, disable new checkouts and drain before stopping staging. The new standalone production project requires separate billing approval.
