# Starts Stripe Checkout for the Founders Edition of Enterprise on a
# workspace. Like SubscriptionCheckout, this grants nothing: the plan arrives
# with the subscription through Pay's webhooks, and Account#current_plan reads
# it from the subscription's plan_slug metadata because the founder price is
# not one the Enterprise plan lists.
class FounderCheckout
  class Unavailable < StandardError; end

  def self.call(account:, success_url:, cancel_url:)
    raise Unavailable, "The #{FounderOffer::PLAN_SLUG} plan is not active" unless FounderOffer.plan

    # Shares the workspace's one open Checkout session with the other
    # checkouts: reused for the founder price, never for anything else.
    SubscriptionCheckout.session_url(account: account, key: "founder:v#{FounderOffer::VERSION}",
      success_url: success_url, cancel_url: cancel_url,
      subscription_data: { metadata: { plan_slug: FounderOffer::PLAN_SLUG, pricing: "founder" } }) { [ line_item ] }
  end

  # The founder price by its lookup key. A test-mode Stripe account (staging,
  # development) that has no such price gets an equivalent inline one, so the
  # flow can be tried there without catalog setup; live mode never invents a
  # price.
  def self.line_item
    price = Stripe::Price.list(lookup_keys: [ FounderOffer::LOOKUP_KEY ], active: true, limit: 1).data.first
    return { price: price.id, quantity: 1 } if price
    raise Unavailable, "No active Stripe price with lookup key #{FounderOffer::LOOKUP_KEY}" unless test_mode?

    { quantity: 1, price_data: { currency: "usd", unit_amount: FounderOffer::PRICE_CENTS,
      recurring: { interval: "month" }, product_data: { name: "ActiveAgent Enterprise (Founders Edition)" } } }
  end

  def self.test_mode?
    Stripe.api_key.to_s.match?(/\A[rs]k_test_/)
  end
end
