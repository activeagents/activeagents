# Plans sold through a Stripe Payment Link

Negotiated pricing (the founder Enterprise price, for one) is sold with a
Stripe Payment Link instead of the in-app checkout. When such a checkout
completes, `PaymentLinkCheckout` puts the buyer's workspace on the plan:

1. Stripe sends `checkout.session.completed` to `/pay/webhooks/stripe`.
2. The buyer is found by the email they paid with. An existing user's own
   workspace is used. A new email gets a user and a workspace, and the usual
   verification email, which signs them in and lets them choose a password.
3. The Stripe customer is recorded on the workspace and Pay syncs the
   subscription. From then on renewals, failed payments and cancellation
   follow Pay's normal webhooks, and the workspace's Subscription page and
   billing portal work.

## What the link needs

Set both on the payment link in Stripe:

- `metadata[plan_slug]`: the slug of an active paid plan (`enterprise`).
  Links without it are ignored, so other products sold from the same Stripe
  account never create workspaces.
- `subscription_data[metadata][plan_slug]`: the same slug. The price is not
  one a plan lists, so `Account#current_plan` reads the plan from the
  subscription's metadata. Without it the workspace stays on free and an
  error is logged.

## Limits

- The buyer is matched by email only. Someone who pays with a different
  address than their ActiveAgents login gets a second user; move the Stripe
  customer by hand in that case.
- A workspace that already has a subscription ends up with two (a warning is
  logged). Cancel the older one in Stripe.

## The Founders Edition link

(For terms particular to one workspace, such as its own plan row or a later
first charge, see [private plan offers](features/private-plan-offers.md),
which also says when to use which.)

`/founders/<token>` is the in-app way to sell the same founder price, and
unlike a Stripe Payment Link it ties the checkout to a workspace before it
starts, so nothing depends on matching emails:

1. The visitor opens the link and creates an account or signs in. Someone
   who signs up from the link is recorded as a founder signup
   (`signup_source = founder_offer`), so the offer holds even when the
   verification email opens in another browser. Their profile page shows the
   Founders Edition plan in place of the plan picker, and submitting it goes
   straight to checkout. Someone who signs in instead comes back to the
   offer page.
2. "Continue to secure checkout" starts Stripe Checkout for their workspace
   at the price with lookup key
   `activeagents_enterprise_founder_monthly_usd_50000_v1` ($500/month), with
   `plan_slug=enterprise` in the subscription's metadata.
3. Pay's webhooks store the subscription and the workspace is on Enterprise.

The link is reusable and is the same for everyone. Admins read it off the
pilot admin page (`/admin/pilots`). It is derived from the app's secret, so
staging and production have different links. To retire every link handed out,
bump `FounderOffer::VERSION`.

A test-mode Stripe account that has no price with that lookup key (staging)
gets an equivalent inline $500/month price, so the flow can be tried there
with a test card. Live mode never invents a price.
