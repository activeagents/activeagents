require "test_helper"
require_relative "../support/pilot_helpers"
require_relative "../support/stripe_api_helpers"

# Stripe's webhook, end to end through Pay: signature check, the queued
# Pay::Webhook, and the subscription sync that gives a workspace its plan.
# Stripe itself is stubbed at the HTTP layer.
class StripeWebhookTest < ActionDispatch::IntegrationTest
  include PilotHelpers
  include StripeApiHelpers

  SECRET = "whsec_test_signing_secret"

  setup do
    create_pilot_plans
    @signing_secret = ENV["STRIPE_SIGNING_SECRET"]
    ENV["STRIPE_SIGNING_SECRET"] = SECRET
    @account = create_account(owner: create_user)
    @account.set_payment_processor(:stripe, processor_id: "cus_webhook")
  end

  teardown { ENV["STRIPE_SIGNING_SECRET"] = @signing_secret }

  test "a signed subscription event syncs a Stripe subscription onto the workspace" do
    stub_stripe(:get, "/v1/subscriptions/sub_webhook",
      stripe_subscription_json(id: "sub_webhook", customer: "cus_webhook", price: "price_pro", status: "trialing",
        trial_end: 14.days.from_now.to_i))

    deliver("customer.subscription.created", id: "sub_webhook", object: "subscription", customer: "cus_webhook")

    assert_response :ok
    assert_equal 0, Pay::Webhook.count, "a processed event is removed"
    subscription = @account.reload.billing_subscription
    assert_instance_of Pay::Stripe::Subscription, subscription
    assert_equal [ "sub_webhook", "price_pro", "trialing" ],
      [ subscription.processor_id, subscription.processor_plan, subscription.status ]
    assert subscription.on_trial?
    assert_equal "pro", @account.current_plan.slug
    assert_equal "trial", @account.access_source
    assert_not_nil subscription.current_period_end
  end

  test "a cancellation made in the customer portal arrives as an update and starts the grace period" do
    now = Time.current.to_i
    stub_stripe(:get, "/v1/subscriptions/sub_webhook",
      stripe_subscription_json(id: "sub_webhook", customer: "cus_webhook", price: "price_pro", now: now))
    deliver("customer.subscription.created", id: "sub_webhook", object: "subscription", customer: "cus_webhook")
    assert @account.reload.paid_subscriber?

    stub_stripe(:get, "/v1/subscriptions/sub_webhook",
      stripe_subscription_json(id: "sub_webhook", customer: "cus_webhook", price: "price_pro", now: now,
        cancel_at_period_end: true))
    deliver("customer.subscription.updated", id: "sub_webhook", object: "subscription", customer: "cus_webhook")

    subscription = @account.reload.billing_subscription
    assert_equal 1, Pay::Subscription.count
    assert subscription.on_grace_period?, "access continues until the period ends"
    assert_equal Time.at(now + 30 * 86_400), subscription.ends_at
  end

  test "an event with a wrong or missing signature is refused and nothing is queued" do
    payload = event_json("customer.subscription.created", id: "sub_webhook", object: "subscription", customer: "cus_webhook")

    assert_no_enqueued_jobs do
      post "/pay/webhooks/stripe", params: payload,
        headers: { "CONTENT_TYPE" => "application/json", "Stripe-Signature" => signature(payload, secret: "whsec_other") }
      assert_response :bad_request

      post "/pay/webhooks/stripe", params: payload, headers: { "CONTENT_TYPE" => "application/json" }
      assert_response :bad_request
    end
    assert_equal 0, Pay::Webhook.count
    assert_nil @account.reload.billing_subscription
  end

  private

  def deliver(type, **object)
    payload = event_json(type, **object)
    with_stripe_key do
      perform_enqueued_jobs do
        post "/pay/webhooks/stripe", params: payload,
          headers: { "CONTENT_TYPE" => "application/json", "Stripe-Signature" => signature(payload) }
      end
    end
  end

  def event_json(type, **object)
    JSON.generate(id: "evt_#{SecureRandom.hex(6)}", object: "event", type: type, livemode: false,
      created: Time.current.to_i, data: { object: object })
  end

  def signature(payload, secret: SECRET)
    now = Time.current
    Stripe::Webhook::Signature.generate_header(now, Stripe::Webhook::Signature.compute_signature(now, payload, secret))
  end
end
