# Private plan offers

Branch: `feat/private-plan-offers` · Status: implemented, not yet merged

## Why

Negotiated plans (a flat-priced team workspace, for example) need to be
sold to one workspace without appearing on `/plans`, with entitlements that
follow the subscription like any public plan. Before this change the only
private path was the pilot invitation, which grants Pro for free and cannot
take payment.

## What changed

**Unlisted plans with their own limits**
- `plans.listed` (default true). `/plans`, `/subscriptions`, `/api/v1/plans`,
  onboarding's `plan_slug`, public checkout and `change_plan` see listed plans
  only, so an unlisted plan cannot be bought or switched to by ID or slug.
- `plans.limits` jsonb: `agent_runs`, `traces`, `retention_days` (-1 is
  unlimited for the first two). A key the row sets overrides the slug tables
  on `Account` (`USAGE_LIMITS`, `TRACE_LIMITS`, `TRACE_RETENTION`); rows
  without limits behave as before.
- `bin/rails billing:create_plan SLUG= NAME= PRICE_CENTS= [SEATS=-1] [LIMITS='{"traces":-1}'] [FEATURES_FROM=enterprise]`
  creates or updates an unlisted plan. Negotiated plans are not seeded, so
  their terms stay out of the repository; it refuses to touch a listed plan.

**Offer links** (`PlanOffer`, `PlanOffersController`)
- `bin/rails billing:offer_link ACCOUNT_ID= PLAN=slug [BILLING_STARTS_ON=YYYY-MM-DD] [EXPIRES_IN_DAYS=14]`
  prints `/plan_offer?token=...`. The token is signed (purpose `plan_offer`),
  expires, and carries the workspace, plan, interval and billing start.
  Nothing is stored.
- Only the named workspace's owner (signed in, verified) can redeem it. It
  stops working if the plan is deactivated or loses its price.
- A billing start sends `subscription_data.billing_cycle_anchor` with
  `proration_behavior: "none"`: the workspace subscribes at checkout and is
  first charged on that date. A start less than an hour away is dropped and
  billing starts at checkout.
- `bin/rails billing:bind_price PLAN=slug PRICE_ID=price_... [INTERVAL=monthly]`
  reads the price from Stripe and records it only if it is an active,
  licensed, recurring USD price for the plan's amount and interval, in the
  key's mode (test or live).

**Checkout sessions**
- `accounts.checkout_price_id` and `checkout_session_id` record the open
  session. It is reused only for the same price; a session for another price
  is expired in Stripe before a new one opens, so a workspace never has two
  payable sessions. Sessions opened before this change are reused as before.

**Entitlement safety (all paid plans)**
- A subscription whose price no plan names reads as Pro and is reported
  (`Account::UnknownPrice`, at most hourly per account), instead of silently
  becoming Free with 3-day retention.
- `past_due` keeps the paid plan while Stripe retries; Stripe's dunning
  settings decide when the subscription ends. `paid_subscriber?` stays
  false while past due.
- After a subscription ends, trace retention keeps the lapsed plan's window
  for 14 days (`Account::RETENTION_GRACE`), as pilot grants already did.

## Operating it

1. Create the product and a monthly price in Stripe (test mode first), with
   metadata `plan_slug=<slug>`.
2. `billing:create_plan` through the migrate job (creates the unlisted row).
3. `billing:bind_price PLAN=<slug> PRICE_ID=price_...` through the migrate job.
4. The workspace owner signs up (or already has a workspace);
   `billing:offer_link ACCOUNT_ID=... PLAN=<slug> BILLING_STARTS_ON=...`.
5. Send the printed link. After checkout, confirm `current_plan` is the
   plan. If the workspace had a pilot grant, revoke it so cancelling does
   not fall back to complimentary Pro.

## Not in this change

- Usage-based overage (included traces/evals, then metered). Needs Stripe
  Billing Meters, a daily usage reporter, and a definition of a billable
  eval. Usage is billed in arrears, so it can follow the first invoices.
- Stripe Tax (`automatic_tax`) and address collection in Checkout.
- An admin UI for offers; the rake task is the interface for now.

## Tests

`test/models/account_billing_test.rb`, `test/services/plan_offer_test.rb`,
`test/services/subscription_checkout_test.rb`,
`test/services/plan_price_binding_test.rb`,
`test/controllers/plan_offers_controller_test.rb` `test/lib/tasks/billing_rake_test.rb`. Full suite:
724 runs; the 2 local-only errors (a Stripe test key in local credentials
reaching WebMock) also fail on `main` locally and not in CI.
