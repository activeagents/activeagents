# Private plan offers

Branch: `feat/private-plan-offers` · PR: #271 · Status: implemented, not yet merged

## Why

A negotiated plan needs to be sold to one workspace without appearing on
`/plans`, with entitlements that follow the subscription like any public
plan. Before this change the private paths were the pilot invitation, which
grants Pro for free and cannot take payment, and the Founders Edition link,
which sells one fixed plan at one fixed price to whoever holds it.

## Founder offer or plan offer?

Both end in Stripe Checkout for a workspace, and both grant nothing until
Pay stores the subscription. They differ in what is being sold and to whom.

| | Founder offer (`FounderOffer`, `/founders/:token`) | Plan offer (`PlanOffer`, `/plan_offer?token=`) |
|---|---|---|
| Sells | Enterprise at the founder price, set in code | Any active plan row with a bound Stripe price, usually an unlisted one |
| For | Anyone holding the link; it can start a signup | One existing workspace; only its owner can redeem |
| Link | One per environment, reusable, no expiry | One row per offer, used once, expires (14 days by default, 60 at most), revocable singly |
| Billing start | At checkout | At checkout, or a date up to one billing period ahead |
| Withdrawn by | Bumping `FounderOffer::VERSION` (all links) | `billing:revoke_offer OFFER_ID=` (one link) |
| Plan is read from | The subscription's `plan_slug` metadata | The plan row that lists the subscription's price |
| Managed from | `/admin/pilots` shows the link | `billing:*` rake tasks |

Use the founder offer for the standing early-customer deal: same terms for
everyone, a link that can be handed out before the person has an account.
Use a plan offer when the terms are particular to one customer (their own
plan row, limits, price, or a deferred first charge) and the link must work
for that workspace only. A Stripe Payment Link (see
[payment-links.md](../payment-links.md)) remains the way to sell outside the
app altogether.

`Account#current_plan` resolves a subscription in this order: the plan row
that lists its price, then the plan its metadata names. All three paths
therefore keep working side by side.

## What changed

**Unlisted plans with their own limits**
- `plans.listed` (default true). `/plans`, `/subscriptions`, `/api/v1/plans`,
  onboarding's `plan_slug`, public checkout and `change_plan` see listed plans
  only, so an unlisted plan cannot be bought or switched to by ID or slug.
- `plans.limits` jsonb: `agent_runs`, `traces` (-1 is unlimited) and
  `retention_days` (1 or more; there is no unlimited retention, because a
  zero or negative window would delete every trace). A key the row sets
  overrides the slug tables on `Account` (`USAGE_LIMITS`, `TRACE_LIMITS`,
  `TRACE_RETENTION`); rows without limits behave as before.
- `bin/rails billing:create_plan SLUG= NAME= PRICE_CENTS= [ANNUAL_PRICE_CENTS=] [SEATS=] [LIMITS='{"traces":-1}'] [FEATURES_FROM=slug]`
  creates an unlisted plan (unlimited seats, no limits of its own and the
  Enterprise features unless said otherwise). Run again with the same `SLUG`,
  it changes only the attributes passed and leaves the rest as stored. It
  refuses to touch a listed plan, refuses to change an amount once a Stripe
  price is bound for it (create a plan with a new slug for new terms), and
  leaves a deactivated plan inactive unless `REACTIVATE=1` is passed.
  Negotiated plans are not seeded, so their terms stay out of the repository.

**Offer links** (`PlanOffer`, `PlanOffersController`)
- `bin/rails billing:offer_link ACCOUNT_ID= PLAN=slug [INTERVAL=monthly] [BILLING_STARTS_ON=YYYY-MM-DD] [EXPIRES_IN_DAYS=14]`
  stores an offer in `plan_offers` (workspace, plan, interval, the Stripe
  price and amount at that moment, billing start, expiry) and prints
  `/plan_offer?token=...`. The token is the offer's signed id (purpose
  `plan_offer`).
- Only the named workspace's owner (signed in, verified) can open or redeem
  it; anyone else holding the link sees a page that names neither the
  workspace nor the terms. The token is not sent to Stripe: the return
  address from Checkout has no token and the offer is found again from the
  browser's session. It stops working when it expires, when it is revoked, once the workspace has
  started a subscription after it was issued (so it cannot be replayed after
  a cancellation), and if the plan is deactivated or its price is unbound or
  replaced.
- `bin/rails billing:offers [ACCOUNT_ID=]` lists offers with their state.
  `bin/rails billing:revoke_offer OFFER_ID=` withdraws one and expires the
  Checkout session opened for it, if one is still open.
- A billing start sends `subscription_data.billing_cycle_anchor` with
  `proration_behavior: "none"`: the workspace subscribes at checkout and is
  first charged on that date. The start must be in the future and at most
  one billing period (a month, or a year for annual) from the day the offer
  is issued; this bound is conservative so that Stripe never refuses the
  date at checkout. A start less than an hour away is dropped and billing
  starts at checkout. An offer's checkout never adds the plan's trial.
- `bin/rails billing:bind_price PLAN=slug PRICE_ID=price_... [INTERVAL=monthly]`
  reads the price from Stripe and records it only if it is an active,
  licensed, recurring USD price for the plan's amount and interval, in the
  key's mode (test or live), with no quantity transformation. A price
  belongs to one plan, and a plan's price is not replaced while
  subscriptions still pay the old one (they are matched to the plan by
  price): create a plan with a new slug for new terms.

**Checkout sessions** (`SubscriptionCheckout`)
- A workspace has one open Checkout session. `accounts.checkout_key` records
  what it was opened for: a public plan price, one offer together with its
  billing start, or the founder price. `checkout_session_id` records the
  Stripe session.
- The session is reused only for the same key. A public session never stands
  in for an offer (or the reverse) even at the same price, and a reissued
  offer with another start date gets its own session, so the date on the
  offer page is the date the session charges.
- Any other open session is expired in Stripe before a new one opens, so a
  workspace never has two payable sessions. `FounderCheckout` goes through
  the same path.
- A session opened before this change has no key or session id. The public
  checkout reuses it as before; an offer or the founder checkout shows "a
  checkout started earlier is still open" until it lapses (within a day).

**Entitlement safety (all paid plans)**
- A subscription whose price no plan lists and whose metadata names no plan
  reads as Free, as it did before, so an unrelated subscription on the same
  Stripe customer never confers paid limits. It is now reported
  (`Account::UnknownPrice`, at most hourly per account), and trace retention
  holds at Pro's window while it lasts, so a pricing mistake cannot delete a
  paying customer's traces before it is noticed.
- `past_due` keeps the paid plan while Stripe retries, for at most 30 days
  from the start of the unpaid period (`Account::PAST_DUE_GRACE`), whatever
  the Stripe account's retry settings are. `paid_subscriber?` stays false
  while past due.
- After a subscription ends, trace retention keeps the lapsed plan's window
  for 14 days (`Account::RETENTION_GRACE`), as pilot grants already did. The
  longest window among recently ended subscriptions is kept, and a checkout
  that never completed counts for nothing.
- With several subscriptions on a workspace, one in good standing wins over
  a past-due one and the newest wins among equals.
- A plan cannot be changed while the subscription is past due: the swap
  would prorate against a period that has not been paid for.

## Operating it

1. Create the product and a monthly price in Stripe (test mode first).
2. `billing:create_plan` through the migrate job (creates the unlisted row).
3. `billing:bind_price PLAN=<slug> PRICE_ID=price_...` through the migrate job.
4. The workspace owner signs up (or already has a workspace);
   `billing:offer_link ACCOUNT_ID=... PLAN=<slug> BILLING_STARTS_ON=...`.
   The job log's line names the offer id.
5. Send the printed link. After checkout, confirm `current_plan` is the
   plan. If the workspace had a pilot grant, revoke it so cancelling does
   not fall back to complimentary Pro.
6. A link sent by mistake: `billing:revoke_offer OFFER_ID=...`.

Check before relying on the past-due grace: in Stripe, Settings → Billing →
Subscriptions and emails → Manage failed payments, what happens to a
subscription when all retries fail. The app caps the entitlement either way,
but a subscription left past due is still open in Stripe.

## Not in this change

- Usage-based overage (included traces/evals, then metered). Needs Stripe
  Billing Meters, a daily usage reporter, and a definition of a billable
  eval. Usage is billed in arrears, so it can follow the first invoices.
- Stripe Tax (`automatic_tax`) and address collection in Checkout.
- An admin UI for offers; the rake tasks are the interface for now.
- A new checkout is refused only while a subscription confers access. A
  subscription that is unpaid, or past the past-due grace, no longer does,
  so the workspace could start a second one; cancel the old subscription in
  Stripe first.
- Checkout attempts are not reconciled with Stripe. A session paid moments
  before it lapses, whose webhook is late, does not stop a new session from
  opening; and the workspace row stays locked across the Stripe calls that
  expire and open sessions. A durable attempt record with an idempotency key
  would close both.
- An open Checkout session outlives its offer's expiry by up to a day
  (revoking the offer does expire it).
- The retention grace of an ended subscription with no end date is counted
  from its last sync, which later webhooks can move.

## Tests

`test/models/account_billing_test.rb`, `test/models/plan_offer_test.rb`,
`test/services/subscription_checkout_test.rb`,
`test/services/plan_price_binding_test.rb`,
`test/controllers/plan_offers_controller_test.rb`,
`test/controllers/founder_offers_controller_test.rb`,
`test/lib/tasks/billing_rake_test.rb`.
