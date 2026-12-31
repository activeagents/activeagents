require "test_helper"
require_relative "../support/pilot_helpers"

class PaymentLinkCheckoutTest < ActiveSupport::TestCase
  include PilotHelpers
  include ActionMailer::TestHelper

  FOUNDER_PRICE = "price_enterprise_founder"

  setup do
    create_pilot_plans
    Plan.create!(name: "ActiveAgent Enterprise", slug: "enterprise", price_cents: 26_900,
      stripe_monthly_price_id: "price_enterprise", included_seats: -1)
  end

  test "a new buyer gets a user, a workspace on the plan, and a sign-in email" do
    account = nil
    assert_difference [ "User.count", "Account.count" ], 1 do
      assert_enqueued_emails 1 do
        account = complete_checkout(email: "Buyer@Example.com", business_name: "Acme")
      end
    end

    user = account.owner
    assert_equal "buyer@example.com", user.email_address
    assert_equal "payment_link", user.signup_source
    assert_not user.email_verified?, "the buyer proves the address by opening the email"
    assert user.email_verification_token.present?
    assert_equal "Acme's Workspace", account.name
    assert_equal "owner", account.account_memberships.find_by!(user: user).role

    assert_equal "enterprise", account.current_plan.slug
    assert account.paid_subscriber?
    assert_equal "subscription", account.access_source
    assert_equal(-1, account.seat_limit)
    assert_equal(-1, account.effective_agent_runs_limit)
    assert_equal FOUNDER_PRICE, account.billing_subscription.processor_plan
  end

  test "an existing user's own workspace is upgraded and no email is sent" do
    user = create_user(email: "owner@example.com")
    account = create_account(owner: user)

    assert_no_difference [ "User.count", "Account.count" ] do
      assert_no_enqueued_emails do
        assert_equal account, complete_checkout(email: "OWNER@example.com")
      end
    end
    assert_equal "enterprise", account.reload.current_plan.slug
    assert_equal "cus_founder", account.payment_processor.processor_id
  end

  test "a redelivered webhook changes nothing" do
    first = complete_checkout(email: "buyer@example.com")
    assert_no_difference [ "User.count", "Account.count", "Pay::Customer.count", "Pay::Subscription.count" ] do
      assert_nil complete_checkout(email: "buyer@example.com")
    end
    assert_equal "enterprise", first.reload.current_plan.slug
  end

  test "the webhook event reaches the service" do
    event = Stripe::Event.construct_from(id: "evt_1", type: "checkout.session.completed",
      data: { object: session(email: "buyer@example.com").to_hash })
    with_subscription do
      Pay::Webhooks.instrument(event: event, type: "stripe.checkout.session.completed")
    end
    assert_equal "enterprise", User.find_by!(email_address: "buyer@example.com").primary_account.current_plan.slug
  end

  test "payment links for anything other than a paid plan are left alone" do
    assert_no_difference [ "User.count", "Pay::Customer.count" ] do
      assert_nil complete_checkout(email: "client@example.com", metadata: {})
      assert_nil complete_checkout(email: "client@example.com", metadata: { plan_slug: "free" })
      assert_nil complete_checkout(email: "client@example.com", metadata: { plan_slug: "retainer" })
      assert_nil complete_checkout(email: "client@example.com", mode: "payment")
      assert_nil complete_checkout(email: "client@example.com", payment_link: nil)
    end
  end

  test "an in-app checkout already tied to a workspace is not handled twice" do
    account = create_account(owner: create_user(email: "owner@example.com"))
    account.pay_customers.create!(processor: "stripe", processor_id: "cus_founder")

    assert_no_difference "Pay::Subscription.count" do
      assert_nil complete_checkout(email: "someone-else@example.com")
    end
    assert_nil User.find_by(email_address: "someone-else@example.com")
  end

  test "a subscription at an unlisted price without plan metadata stays on free" do
    account = create_account(owner: create_user)
    create_paid_subscription(account, price: FOUNDER_PRICE)
    assert_equal "free", account.current_plan.slug

    account.billing_subscription.update!(metadata: { "plan_slug" => "enterprise" })
    assert_equal "enterprise", account.reload.current_plan.slug
  end

  test "a listed price wins over plan metadata" do
    account = create_account(owner: create_user)
    create_paid_subscription(account, price: "price_pro").update!(metadata: { "plan_slug" => "enterprise" })
    assert_equal "pro", account.current_plan.slug
  end

  private

  def session(email:, business_name: nil, metadata: { plan_slug: "enterprise", pricing: "founder" },
    mode: "subscription", payment_link: "plink_founder")
    Stripe::Checkout::Session.construct_from(id: "cs_founder", object: "checkout.session", mode: mode,
      payment_link: payment_link, customer: "cus_founder", subscription: "sub_founder", client_reference_id: nil, payment_intent: nil,
      customer_email: nil, customer_details: { email: email, business_name: business_name }, metadata: metadata)
  end

  def complete_checkout(**options)
    with_subscription { PaymentLinkCheckout.call(session(**options)) }
  end

  # The subscription Stripe would return for the session, as the payment
  # link's subscription_data creates it.
  def with_subscription(&block)
    now = Time.current.to_i
    subscription = Stripe::Subscription.construct_from(id: "sub_founder", object: "subscription",
      customer: "cus_founder", status: "active", created: now, current_period_start: now,
      current_period_end: now + 30 * 86_400, application_fee_percent: nil, pause_collection: nil,
      trial_end: nil, ended_at: nil, cancel_at: nil, cancel_at_period_end: false, default_payment_method: nil,
      latest_invoice: nil, metadata: { plan_slug: "enterprise", pricing: "founder", seats_included: "unlimited" },
      items: { object: "list", has_more: false, data: [ { id: "si_1", quantity: 1, metadata: {},
        price: { id: FOUNDER_PRICE, recurring: { usage_type: "licensed" } } } ] })
    with_method(Stripe::Subscription, :retrieve, ->(*) { subscription }, &block)
  end
end
