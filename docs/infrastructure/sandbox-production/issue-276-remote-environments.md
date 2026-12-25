# Connect a permissioned development machine as an ActiveAgents sandbox runtime

[Issue #276](https://github.com/activeagents/activeagents/issues/276) · Proposal only · No implementation branch or release assigned

## User story

As a developer, I want to pair my laptop or a dedicated development box with my ActiveAgents account, choose which repositories it may run, and review the resulting traces and diffs in the dashboard. I should be able to pause or revoke it at any time.

## First milestone

One owner, one approved repository, one disposable checkout and one session at a time. Start with an owner-initiated evaluation against a trusted commit on a Linux development machine. Keep managed Incus available as an explicit alternative. Use the existing session UI for progress, cancellation, traces and a local patch. Publishing changes requires separate approval.

1. In **Settings → Environments**, choose **Connect machine**. A local runner displays a short-lived pairing code and the user confirms the account, machine name, workspace, repository and capabilities in the dashboard. Use [OAuth device authorization](https://www.rfc-editor.org/rfc/rfc8628.html) as a reference. Store a revocable device credential in the OS credential store.
2. The runner polls outbound over HTTPS and reports capabilities, version, last contact and availability. No inbound ports. [Claude Code Remote Control](https://code.claude.com/docs/en/remote-control) uses a similar connection pattern.
3. Choose **Managed cloud** or a named machine when starting a session. Show offline, busy, paused and revoked states. Bind workspace, user, repository, approved commit, backend and machine to the session. Never silently reroute a disconnected job to another machine or to cloud.
4. Require local approval of the exact checkout and allowed actions. Run repository code in a fresh restricted container or VM. Keep host credentials, home directories, SSH agents, container sockets and unrelated files outside it. Default to no network access or secrets. Review any exception explicitly. Do not schedule untrusted pull requests on personal machines. See [GitHub’s self-hosted runner guidance](https://docs.github.com/en/actions/reference/security/secure-use#hardening-for-self-hosted-runners).
5. Lease work to the paired device with short expirations, heartbeats and idempotent result delivery. Stop locally on cancellation or lease expiry, even during a partition. Redact output before upload. Record approvals, dispatch, termination and cleanup in the audit log.

## Engineering notes

The [engine orchestrator](https://github.com/activeagents/activeagent/blob/3d7a2039abe165380daab704a76941253e4dd0e3/actionagent/app/services/action_agent/sandbox_orchestrator.rb) already supports registered backends. Introduce a remote adapter and session-aware backend resolution. Provisioning, code sessions, fix verification, capability checks and cleanup currently construct the default orchestrator. Route all of them by the saved session, including retries. Preserve the existing default for older sessions. Keep long-running work off request threads and avoid blocking queue workers while a device is offline.

Run the initial evaluation inside the remote environment and return typed results. A remote localhost URL is unusable from Cloud Run. Defer live browser and MCP forwarding until there is a session-scoped relay. Defer shared team machines, always-on approvals, provider login and unattended PR publication.

## Acceptance tests

- [ ] Expired or replayed pairing codes, wrong owners, another workspace and unapproved repositories are rejected.
- [ ] An approved fixture evaluation streams progress and returns a trace and a reviewable diff. A sentinel outside the checkout and host credentials remain inaccessible.
- [ ] A disconnect mid-job cannot cause duplicate execution, fallback to cloud or output being attributed to another session. Reconnect resumes from the last acknowledged event.
- [ ] Revocation blocks new leases immediately and stops running work within one lease period. Local cleanup succeeds after a crash or restart.
- [ ] Existing managed checkouts, trace review, cancellation and cleanup still pass. No machine is needed for existing cloud users.

## Sizing and related work

Rough estimate for one experienced engineer using existing auth and container tooling, subject to a pairing and lease prototype. Allow 3–5 days for that spike, 2–4 weeks total for a private Linux pilot, and 6–10 weeks total for a hardened beta with macOS support, signed updates and recovery testing. Browser relay and team delegation need separate estimates.

Related work includes [session workspace and diffs](https://github.com/activeagents/activeagent/pull/812), [Ask evaluation drafts](https://github.com/activeagents/activeagent/pull/818) and [sandbox login boundaries](https://github.com/activeagents/activeagent/issues/578).
