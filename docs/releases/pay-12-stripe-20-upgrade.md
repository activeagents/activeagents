# Pay 12 and stripe-ruby 20 upgrade

Branch `chore/pay-12-stripe-20`. Supersedes the two Dependabot PRs that could
not land alone: #206 (pay 12.3.0, which refuses to boot against stripe 12) and
#166 (stripe 20.0.0, which pay 7.3 refuses). Pay pins the stripe gem's major
version, so the two move together.

## What changed

| Gem | From | To |
|-----|------|----|
| `pay` | 7.3.0 | 12.3.0 (`~> 12.3`) |
| `stripe` | 12.6.0 | 20.1.0 (`~> 20.0`) |

Stripe API version is now whatever stripe-ruby 20 pins (`2026-10-28.endive`
in 20.1.0, `lib/stripe/api_version.rb`); Pay 12.3 was written against
`2026-09-30.endive`. That is the version of the app's own API calls. Webhook
payloads keep the version the endpoint was created with (see "Webhook
endpoint" below).

The claims below were checked against the unpacked `pay-12.3.0` and
`stripe-20.1.0` gem sources and Pay's `CHANGELOG.md` / `UPGRADE.md` for
7.3 to 12.3, after merging main (which had added `FounderCheckout`,
`PaymentLinkCheckout` and `bin/stripe-live-setup`).

### Breaking changes that touch this app

* **Pay 8: single table inheritance.** Every Pay row carries a `type`
  (`Pay::Stripe::Customer`, `Pay::FakeProcessor::Subscription`, ...) and
  processor behaviour lives on the subclass. A bare `Pay::Subscription` no
  longer answers `active?`/`paused?`, and a bare `Pay::Customer` has no
  `api_record`, `checkout` or `billing_portal`. The owner's `pay_customers`
  association is declared on the base class, so
  `account.pay_customers.create!(processor: "stripe", ...)` writes a row
  with no `type`. `set_payment_processor`, `add_payment_processor` and
  `subscribe` set it. One place in the app did not: `PaymentLinkCheckout`
  recorded the Payment Link buyer's Stripe customer through the association.
  Pay's sync still finds such a row (`Pay::Sync#find_pay_customer` looks on
  the base class), but syncing the subscription's payment method calls
  `pay_customer.api_record` and raised `NoMethodError`; the customer row was
  already committed, so the redelivered webhook skipped it, and the billing
  portal raised for that workspace. It now creates a
  `Pay::Stripe::Customer`. Test fixtures that inserted rows through the
  association go through `set_payment_processor` or `Pay::Stripe::Customer`.
  `pay_payment_methods.type` is renamed to `payment_method_type`; nothing in
  the app reads it.
* **Pay 10: `object` column.** `pay_customers`, `pay_charges` and
  `pay_subscriptions` gain a jsonb `object` copy of the Stripe object. Charge
  details moved under `stripe_invoice`; the app does not render charges.
* **Pay 11: owner associations renamed** to `pay_charges` and
  `pay_subscriptions`. The app reads `account.pay_customers ... .subscriptions`
  (the `Pay::Customer` association, unchanged), so no code change.
* **Pay 12: Stripe failures are always `Pay::Stripe::Error`.** `checkout` and
  `billing_portal` used to let `Stripe::StripeError` through. The checkout
  action already rescues `Pay::Error`, so it keeps working; the raw error is
  `error.cause`. Duplicate `processor_id`s now raise
  `ActiveRecord::RecordNotUnique` (unique indexes) instead of `RecordInvalid`.
* **stripe-ruby 13+: `StripeClient#execute_request` is gone.**
  `StagingProBilling`, `script/staging_billing_diagnostics.rb` and
  `bin/stripe-live-setup` now call
  `raw_request(method, path, params:, opts:)`, which returns a
  `Stripe::StripeResponse` (`lib/stripe/stripe_client.rb`,
  `lib/stripe/stripe_response.rb`); its `data` is the same symbol-keyed
  parsed body the old `.first.data` was. It has no `to_hash`. The
  idempotency key moves from a literal header to `opts[:idempotency_key]`.
* **Pay 12 webhook controller.** Signature checking is unchanged for this
  app: `Pay::Stripe.signing_secret` still reads `STRIPE_SIGNING_SECRET`,
  which `config/initializers/pay.rb` fills from `STRIPE_WEBHOOK_SECRET`. A
  bad or missing signature, or no configured secret, answers 400. Test-mode
  events are still queued unless `STRIPE_WEBHOOK_RECEIVE_TEST_EVENTS` is
  false.
* **Pay 10/11/12 subscribe to three more Stripe events**: `charge.updated`,
  `invoice.updated` and `payment_method.automatically_updated`.
  `bin/stripe-live-setup` lists them now; the existing endpoints do not send
  them until that script is rerun. Nothing this app shows depends on them
  (they keep charge balance transactions, the cached latest invoice and
  replaced cards current).
* **Pay 12.2: a Stripe subscription with status `paused`** (a trial that
  ended with no payment method) answers `paused?` and `resumable?`, and
  `resume` bills it immediately instead of raising. It was not `active?`
  before either, so the workspace reads as Free as it did, and the app's
  resume action only acts on an active subscription.
* **stripe-ruby 20: `payment_method_types` removed** from Checkout Session
  creation (now `allowed_payment_method_types`). The app never passed it.

Checked and unchanged for this app: `checkout(mode: "subscription", ...)`,
`billing_portal(return_url:)`, `swap(price_id)`, `cancel`, `resume`,
`on_trial?`, the `pay_customer stripe_attributes:` option, the status names
(`active`, `trialing`, `past_due`, ...), and `Stripe::Price.list`.
`SubscriptionsController#billing_portal`, `#change_plan`, `#resume` and
`#destroy` do not rescue Stripe failures, before or after this upgrade.

Not applicable: Paddle, Braintree and Lemon Squeezy changes, receipts 3.0,
the SCA confirmation view (not copied into the app), Stripe Connect.

## Migrations

Copied with `bin/rails pay:install:migrations`; `create_pay_tables` was
already installed, so only two were added:

* `20261031204507_add_pay_sti_columns.pay.rb` adds `type` to all five Pay
  tables, renames `pay_payment_methods.type`, and backfills `type` on
  existing customers, charges, subscriptions and payment methods from the
  `processor` column. This is a data migration: it touches every existing
  `pay_customers` row (Stripe and `fake_processor` comps alike, soft-deleted
  ones too), so customers created the old way by `PaymentLinkCheckout`
  before this release are typed as well.
* `20261031204508_add_object_to_pay_models.pay.rb` adds the jsonb `object`
  column to customers, charges and subscriptions (nullable, no backfill;
  Pay fills it on the next sync or webhook).

Both are Pay's migrations unchanged and both are reversible. Their
timestamps are older than main's five `20261112` migrations; `db:migrate`
runs any version that has not run, whatever its place in the order, and
`db/schema.rb` keeps main's `2026_11_12_000005` version.

Checked on a scratch PostgreSQL 16 database: main's schema loaded, a Stripe
and a `fake_processor` customer inserted the pre-STI way with a
subscription, a charge and a payment method (`type = 'card'`) each, then
`db:migrate` with eager loading on. Every row came out typed
(`Pay::Stripe::*` / `Pay::FakeProcessor::*`), `payment_method_type` kept
`card`, and `Account#billing_subscription` read the subscription.
`db:migrate:down` for both restored the old columns and values, and
migrating up again typed the rows again.

### Deploy order

The deploy workflows roll the new image out first and run the migrate job
after it (`migrate` has `needs: deploy`; the service skips `db:prepare` at
boot). Neither order is free of a gap for this release, because Pay 7
cannot read typed rows and Pay 12 cannot read untyped ones:

* Between the new revision serving and the migrate job finishing (normally a
  minute or two), any request that reads a workspace's subscription fails:
  `Account#billing_subscription` gets a bare `Pay::Subscription`, which has
  no `paused?`. That is every signed-in page of a workspace that has a
  subscription or a comp. Stripe redelivers webhooks that fail in the gap.
* If the migrate job fails, the app stays in that state until the job is
  fixed and rerun, or the previous image is redeployed.
* Rolling back to a Pay 7 image after the migration needs the two migrations
  rolled back first (`db:migrate:down` for `20261031204508`, then
  `20261031204507`); Pay 7 raises `ActiveRecord::SubclassNotFound` on typed
  rows.

Deploy this in a quiet hour and watch the migrate job.

## Webhook endpoint

Pay re-fetches subscriptions, charges, customers and payment methods by id,
so those handlers do not depend on the version of the webhook payload. Four
handlers read the invoice straight from the payload
(`invoice.upcoming`, `invoice.updated`, `invoice.payment_failed`,
`invoice.payment_action_required`) and call `invoice.parent`, which exists
from API version `2025-03-31.basil`. On an endpoint pinned to an older
version those four events fail in `Pay::Webhooks::ProcessJob` (no
payment-failed or renewal email); subscription state is not affected.
`bin/stripe-live-setup` creates endpoints without an `api_version`, so they
carry the account's default version from the day they were created. The
staging-billing-diagnostics report prints each staging endpoint's
`api_version` and `enabled_events`.

## Tests

Stripe is stubbed at the HTTP layer (WebMock), so Pay and stripe-ruby build
the requests and parse the responses themselves; nothing reaches Stripe.

* `test/integration/stripe_webhook_test.rb`: a signed
  `customer.subscription.created` posted to `/pay/webhooks/stripe` becomes a
  `Pay::Stripe::Subscription` and the workspace reads as Pro on trial; a
  `customer.subscription.updated` with `cancel_at_period_end` starts the
  grace period; a wrong or missing signature answers 400 and queues nothing.
* `test/services/payment_link_checkout_test.rb`: a Payment Link
  `checkout.session.completed` whose subscription carries a card gives the
  buyer a `Pay::Stripe::Customer`, a `Pay::Stripe::Subscription` and the
  card, and `set_payment_processor(:stripe)` finds that customer afterwards.
* `test/services/staging_pro_billing_test.rb`: provisioning through the real
  `Stripe::StripeClient#raw_request` (parsed responses, form bodies,
  idempotency keys, a 401), and the fake client returns a
  `Stripe::StripeResponse`.

`script/staging_billing_diagnostics.rb` and `bin/stripe-live-setup` run
outside the app and have no test; their request wrapper is the same one
line as `StagingProBilling#request`.

## Verified locally

* `bin/rails test` on PostgreSQL 16 with `PARALLEL_WORKERS=1` and no master
  key, and RuboCop; CI adds Brakeman and the production eager-load check.
* The migration run on existing rows described under "Migrations".
* The request wrapper of `bin/stripe-live-setup` against stubbed HTTP: a
  read, a 404 read, a write with its idempotency key, a list and a 401.

## To verify on staging

Nothing above was run against Stripe. Before production:

1. Deploy with the migrate job and check the two migrations ran; spot-check
   that `Pay::Customer`, `Pay::Subscription`, `Pay::Charge` and
   `Pay::PaymentMethod` each have `where(type: nil).count` of 0.
2. **Checkout**: from a fresh test workspace, start a Pro checkout in Stripe
   test mode, pay with a test card, and confirm the `checkout.session.completed`
   and `customer.subscription.created` webhooks produce an active
   `Pay::Stripe::Subscription` and the workspace reads as Pro.
3. **Customer portal**: open the billing portal from Subscription, change
   nothing, return; then cancel from the portal and confirm the
   `customer.subscription.updated` webhook marks `ends_at`.
4. **Webhook delivery**: in the Stripe dashboard check the staging endpoint
   (`/pay/webhooks/stripe`) is delivering 2xx and that no
   `Pay::Webhooks::ProcessJob` failed for the events of steps 2 and 3.
5. Run the **staging-billing-diagnostics** workflow; the report should still
   print `key_accounts` and `staging_webhooks` for the environment key, which
   proves `raw_request` works against the real API. Read `api_version` of
   the staging endpoint from it: it must be `2025-03-31.basil` or later (see
   "Webhook endpoint"). Check the production endpoint's version in the
   Stripe dashboard the same way.
6. Run the staging Pro catalog task (`stripe_setup.rake`) once; it should
   report the existing prices unchanged and make no writes.
7. **Payment Link**: buy through a test-mode Payment Link whose metadata
   names a paid plan, with an email that has no account. The buyer should
   get the sign-in email, a workspace on that plan, and a working billing
   portal.
8. Optional: `bin/stripe-live-setup --dry-run` (and `--env staging
   --dry-run`) should report the three events it would add to each
   endpoint; run it without `--dry-run` to add them.
