# Stubs Stripe at the HTTP layer, so Pay and stripe-ruby run for real: the
# request is built, the JSON body parsed, and the Stripe objects constructed
# by the gems rather than by the test. Nothing here reaches Stripe.
module StripeApiHelpers
  STRIPE_API = "https://api.stripe.com".freeze

  # stripe-ruby refuses to build a request without a key.
  def with_stripe_key(key = "sk_test_stubbed")
    original = Stripe.api_key
    Stripe.api_key = key
    yield
  ensure
    Stripe.api_key = original
  end

  # Matches the path whatever expand[] or filter parameters follow it. A
  # block receives the request and returns stripe_json(...) for it.
  def stub_stripe(method, path, body = nil, status: 200, &block)
    stub_request(method, %r{\A#{Regexp.escape(STRIPE_API + path)}(\?.*)?\z}).to_return(block || stripe_json(body, status: status))
  end

  def stripe_json(body, status: 200)
    { status: status, body: JSON.generate(body), headers: { "Content-Type" => "application/json" } }
  end

  # A subscription as the API version stripe-ruby 20 pins returns it: the
  # billing period lives on the items, not on the subscription.
  def stripe_subscription_json(id:, customer:, price:, status: "active", metadata: {}, trial_end: nil,
    cancel_at_period_end: false, default_payment_method: nil, now: Time.current.to_i)
    { id: id, object: "subscription", customer: customer, status: status, created: now,
      application_fee_percent: nil, pause_collection: nil, trial_end: trial_end, ended_at: nil, cancel_at: nil,
      cancel_at_period_end: cancel_at_period_end, default_payment_method: default_payment_method,
      latest_invoice: nil, metadata: metadata,
      items: { object: "list", has_more: false, url: "/v1/subscription_items?subscription=#{id}",
        data: [ { id: "si_#{id}", object: "subscription_item", quantity: 1, metadata: {},
          current_period_start: now, current_period_end: now + 30 * 86_400,
          price: { id: price, object: "price", recurring: { interval: "month", usage_type: "licensed" } } } ] } }
  end

  def stripe_card_json(id:, customer:)
    { id: id, object: "payment_method", customer: customer, type: "card",
      card: { brand: "visa", last4: "4242", exp_month: 12, exp_year: 2030 } }
  end
end
