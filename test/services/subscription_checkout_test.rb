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

  def checkout(plan, price_id, anchor: nil)
    SubscriptionCheckout.call(account: @account, plan: plan, price_id: price_id, billing_cycle_anchor: anchor,
      success_url: "https://example.test/ok", cancel_url: "https://example.test/cancel")
  end

  test "a billing start anchors the subscription with no proration" do
    anchor = Time.utc(2030, 3, 1)
    checkout(@custom_plan, "price_custom_monthly", anchor: anchor)

    data = @customer.calls.last[:subscription_data]
    assert_equal anchor.to_i, data[:billing_cycle_anchor]
    assert_equal "none", data[:proration_behavior]
    assert_equal [ { price: "price_custom_monthly", quantity: 1 } ], @customer.calls.last[:line_items]
  end

  test "an open session is reused for the same price and expired for another" do
    first = checkout(@pro_plan, "price_pro_monthly")
    assert_equal first, checkout(@pro_plan, "price_pro_monthly")
    assert_empty @expired

    offer_url = checkout(@custom_plan, "price_custom_monthly")
    assert_not_equal first, offer_url
    assert_equal [ "cs_1" ], @expired, "the Pro session is expired before the offer's opens"
    assert_equal [ "price_custom_monthly", "cs_2" ], @account.reload.values_at(:checkout_price_id, :checkout_session_id)
    assert_equal 2, @customer.calls.size
  end

  test "a session opened before prices were recorded is reused as before" do
    @account.update!(checkout_url: "https://checkout.stripe.test/legacy", checkout_expires_at: 1.hour.from_now)

    assert_equal "https://checkout.stripe.test/legacy", checkout(@pro_plan, "price_pro_monthly")
    assert_empty @customer.calls
  end

  test "a workspace with a subscription cannot open another checkout" do
    subscribe(@account, price_id: "price_pro_monthly")

    assert_raises(SubscriptionCheckout::AlreadySubscribed) { checkout(@custom_plan, "price_custom_monthly") }
  end
end
