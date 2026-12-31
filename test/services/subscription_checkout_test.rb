# frozen_string_literal: true

require "test_helper"
require_relative "../support/billing_helpers"

class SubscriptionCheckoutTest < ActiveSupport::TestCase
  include BillingHelpers

  class FakeCustomer
    attr_reader :calls

    def initialize
      @calls = []
    end

    def checkout(**params)
      @calls << params
      Struct.new(:id, :url, :expires_at).new("cs_#{@calls.size}", "https://checkout.stripe.test/#{@calls.size}", 1.day.from_now.to_i)
    end
  end

  setup do
    create_billing_plans
    @account = create_account(owner: create_user)
    @customer = FakeCustomer.new
    customer = @customer
    @account.define_singleton_method(:set_payment_processor) { |*| customer }
    @expired = []
    expired = @expired
    SubscriptionCheckout.singleton_class.send(:alias_method, :original_expire_session, :expire_session)
    SubscriptionCheckout.define_singleton_method(:expire_session) { |id| expired << id }
  end

  teardown do
    SubscriptionCheckout.singleton_class.send(:alias_method, :expire_session, :original_expire_session)
    SubscriptionCheckout.singleton_class.send(:remove_method, :original_expire_session)
  end

  URLS = { success_url: "https://example.test/ok", cancel_url: "https://example.test/cancel" }.freeze

  def checkout(plan, price_id)
    SubscriptionCheckout.call(account: @account, plan: plan, price_id: price_id, **URLS)
  end

  # The offer's account is the instance whose payment processor is faked.
  def offer_checkout(offer)
    offer.account = @account
    SubscriptionCheckout.for_offer(offer: offer, **URLS)
  end

  def offer(plan = @custom_plan, **options)
    PlanOffer.issue(account: @account, plan: plan, **options)
  end

  test "an offer's billing start anchors the subscription with no proration and no trial" do
    @custom_plan.update!(trial_days: 14)
    starts_on = 2.weeks.from_now.to_date
    offer_checkout(offer(billing_starts_on: starts_on))

    data = @customer.calls.last[:subscription_data]
    assert_equal starts_on.in_time_zone("UTC").to_i, data[:billing_cycle_anchor]
    assert_equal "none", data[:proration_behavior]
    assert_not data.key?(:trial_period_days), "an offer's terms are its own; the plan's trial is not added"
    assert_equal [ { price: "price_custom_monthly", quantity: 1 } ], @customer.calls.last[:line_items]
  end

  test "an offer without a billing start bills at checkout, with no trial" do
    @custom_plan.update!(trial_days: 14)
    offer_checkout(offer)

    assert_equal({}, @customer.calls.last[:subscription_data])
  end

  test "the public checkout keeps the plan's trial" do
    @pro_plan.update!(trial_days: 14)
    checkout(@pro_plan, "price_pro_monthly")

    assert_equal({ trial_period_days: 14 }, @customer.calls.last[:subscription_data])
  end

  test "an open session is reused for the same public price and expired for another checkout" do
    first = checkout(@pro_plan, "price_pro_monthly")
    assert_equal first, checkout(@pro_plan, "price_pro_monthly")
    assert_empty @expired

    offer_url = offer_checkout(offer)
    assert_not_equal first, offer_url
    assert_equal [ "cs_1" ], @expired, "the Pro session is expired before the offer's opens"
    assert_equal [ "price_custom_monthly", "cs_2" ], @account.reload.values_at(:checkout_price_id, :checkout_session_id)
    assert_equal 2, @customer.calls.size
  end

  test "a public session never satisfies an offer for the same price, nor the reverse" do
    public_url = checkout(@pro_plan, "price_pro_monthly")

    pro_offer = offer(@pro_plan, billing_starts_on: 2.weeks.from_now.to_date)
    offer_url = offer_checkout(pro_offer)
    assert_not_equal public_url, offer_url, "the public session bills at once; the offer promises a later date"
    assert_equal [ "cs_1" ], @expired
    assert @customer.calls.last[:subscription_data].key?(:billing_cycle_anchor)

    assert_not_equal offer_url, checkout(@pro_plan, "price_pro_monthly")
    assert_equal [ "cs_1", "cs_2" ], @expired
    assert_not @customer.calls.last[:subscription_data].key?(:billing_cycle_anchor)
  end

  test "an offer reuses its own session, and a reissued offer with another start gets a new one" do
    first_offer = offer(billing_starts_on: 2.weeks.from_now.to_date)
    first = offer_checkout(first_offer)
    assert_equal first, offer_checkout(PlanOffer.find(first_offer.id))
    assert_equal 1, @customer.calls.size

    corrected = offer(billing_starts_on: 3.weeks.from_now.to_date)
    assert_not_equal first, offer_checkout(corrected)
    assert_equal [ "cs_1" ], @expired
    assert_equal corrected.billing_starts_at.to_i, @customer.calls.last[:subscription_data][:billing_cycle_anchor]
  end

  test "an offer whose billing start has arrived does not reuse the session that deferred billing" do
    deferred = offer(billing_starts_on: 2.days.from_now.to_date)
    first = offer_checkout(deferred)

    travel_to deferred.billing_starts_at - 10.minutes do
      assert_not_equal first, offer_checkout(PlanOffer.find(deferred.id))
      assert_equal({}, @customer.calls.last[:subscription_data])
    end
  end

  test "revoking an offer expires the session opened for it, and only that" do
    revoked = offer
    revoked.account = @account
    offer_checkout(revoked)
    revoked.revoke!

    assert_equal [ "cs_1" ], @expired
    assert_nil @account.reload.checkout_url
    assert_nil @account.checkout_key

    public_url = checkout(@pro_plan, "price_pro_monthly")
    other = offer
    other.account = @account
    other.revoke!
    assert_equal [ "cs_1" ], @expired, "a session opened for something else is left alone"
    assert_equal public_url, @account.reload.checkout_url
  end

  test "a session opened before keys were recorded is reused by the public checkout only" do
    @account.update!(checkout_url: "https://checkout.stripe.test/legacy", checkout_expires_at: 1.hour.from_now)

    assert_equal "https://checkout.stripe.test/legacy", checkout(@pro_plan, "price_pro_monthly")
    assert_raises(SubscriptionCheckout::SessionPending) { offer_checkout(offer) }
    assert_empty @customer.calls
    assert_empty @expired

    travel 2.hours do
      assert_equal "https://checkout.stripe.test/1", offer_checkout(offer)
    end
  end

  test "the founder checkout shares the open session: reused for itself, replaced for anything else" do
    Plan.create!(name: "Enterprise", slug: "enterprise", price_cents: 20_000, included_seats: -1)
    original = FounderCheckout.method(:line_item)
    FounderCheckout.define_singleton_method(:line_item) { { price: "price_founder", quantity: 1 } }

    founder = FounderCheckout.call(account: @account, **URLS)
    assert_equal founder, FounderCheckout.call(account: @account, **URLS)
    assert_equal 1, @customer.calls.size
    assert_equal({ plan_slug: "enterprise", pricing: "founder" }, @customer.calls.last[:subscription_data][:metadata])

    assert_not_equal founder, checkout(@pro_plan, "price_pro_monthly")
    assert_equal [ "cs_1" ], @expired
    assert_not_equal founder, FounderCheckout.call(account: @account, **URLS)
    assert_equal [ "cs_1", "cs_2" ], @expired
  ensure
    FounderCheckout.define_singleton_method(:line_item, original) if original
  end

  test "a workspace with a subscription cannot open another checkout" do
    Plan.create!(name: "Enterprise", slug: "enterprise", price_cents: 20_000, included_seats: -1)
    pending_offer = offer
    subscribe(@account, price_id: "price_pro_monthly", created_at: 1.day.ago)

    assert_raises(SubscriptionCheckout::AlreadySubscribed) { offer_checkout(pending_offer) }

    assert_raises(SubscriptionCheckout::AlreadySubscribed) { checkout(@pro_plan, "price_pro_monthly") }
    assert_raises(SubscriptionCheckout::AlreadySubscribed) { FounderCheckout.call(account: @account, **URLS) }
  end
end
