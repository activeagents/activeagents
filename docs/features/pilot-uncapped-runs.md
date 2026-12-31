# Run allowance for complimentary Pro pilots

Status: ready for review on `feat/pilot-uncapped-runs` (PR #228) · Environment: all (host app; one additive migration)

## Decision

Pilot workspaces keep the normal Pro limits. An earlier version of this branch
removed the run cap for every complimentary pilot; that was decided against
(keep the cap for now, raise it for a workspace later if it is needed), so the
blanket change is gone. What the branch adds instead is the means to raise the
limit for one workspace, off by default. Deploying it changes no workspace's
limits.

## What it does

- `pro_access_grants.agent_runs_limit` (nullable integer, no default): the
  workspace's monthly run allowance. `NULL` keeps the plan's cap, `-1` is
  unlimited, any other positive number is a cap. Existing grants get `NULL`.
- `Account#effective_agent_runs_limit` returns the larger of the plan's cap
  and the active grant's allowance. Everything downstream (`can_run_agent?`,
  `agent_runs_remaining`, `usage_stats`, the engine's `quota_checker`, the
  usage API) reads that one method, and already understood `-1` because
  Enterprise uses it.
- Unlimited is withheld while the workspace has no provider key of its own
  (`Account#pilot_unlimited_runs_withheld?`): its runs would be billed to the
  platform's provider keys with nothing bounding them, so the plan's cap
  applies instead.
- Only a verified platform administrator can set it: the field is in the grant
  form on `/admin/pilots`, which goes through `ProAccess.grant!`.
- The allowance stops applying when the grant expires or is revoked. Revoking
  clears the stored value.
- `/admin/pilots` shows runs and traces this period against the effective
  limits, and the grant's allowance, per workspace. The trace counts come from
  one grouped query for the page.

## Limits by access

| Access | Monthly agent runs |
|---|---|
| Free | 25 |
| Pro: subscription, trial, or pilot grant with no allowance | 10,000 |
| Pilot grant with an allowance of N, subscribed or not | the larger of N and the plan's cap |
| Pilot grant with an unlimited allowance, own provider key stored | unlimited |
| Pilot grant with an unlimited allowance, no provider key stored | the plan's cap |
| Enterprise | unlimited |

The trace quota (25,000 a month on Pro) and retention are unchanged. 10,000
runs can produce more than 25,000 traces, so a workspace given a large run
allowance may reach the trace quota first; raising that is not part of this
change.

## Known limit of the provider-key guard

The guard asks whether the workspace has stored any provider key, because the
quota check runs before the provider of a run is known. A workspace with a key
for one provider that runs agents on another still uses the platform's key for
the other provider. A numeric allowance is the bounded choice.

## Tests

- `test/services/pro_access_test.rb`: default pilot capped at Pro; an
  allowance raises the limit and is audited; unlimited with and without a
  provider key; subscription and grant together; the allowance ending with
  the grant; authorization and validation.
- `test/integration/pilot_administration_test.rb`: an administrator sets an
  allowance through the form, the page renders every case, and a workspace
  owner cannot set one.
- `test/controllers/api/agents_controller_test.rb`: a pilot workspace at the
  Pro cap is refused with 402.
