# frozen_string_literal: true

require "test_helper"
require_relative "../support/billing_helpers"

class PlanPriceBindingTest < ActiveSupport::TestCase
  include BillingHelpers

  class FakeStripe
    def initialize(price)
      @price = price
    end

    def execute_request(_method, _path, **)
      [ Struct.new(:data).new(@price) ]
    end
  end

  setup { create_billing_plans }

  def stripe_price(**overrides)
    { id: "price_new", livemode: false, active: true, currency: "usd", type: "recurring", billing_scheme: "per_unit",
      unit_amount: 10_000, recurring: { interval: "month", interval_count: 1, usage_type: "licensed" } }.merge(overrides)
  end

  def bind(price, key: "sk_test_abc")
    PlanPriceBinding.new(plan: @custom_plan, interval: "monthly", price_id: "price_new", api_key: key,
      client: FakeStripe.new(price)).bind!
  end

  test "records a price that matches the plan" do
    result = bind(stripe_price)

    assert_equal "price_new", @custom_plan.reload.stripe_monthly_price_id
    assert_equal false, result[:livemode]
  end

  test "refuses a price whose amount, mode, interval or usage type differs" do
    [
      stripe_price(unit_amount: 9900),
      stripe_price(livemode: true),
      stripe_price(active: false),
      stripe_price(recurring: { interval: "year", interval_count: 1, usage_type: "licensed" }),
      stripe_price(recurring: { interval: "month", interval_count: 1, usage_type: "metered" })
    ].each do |price|
      assert_raises(PlanPriceBinding::Mismatch) { bind(price) }
    end
    assert_equal "price_custom_monthly", @custom_plan.reload.stripe_monthly_price_id
  end

  test "refuses a price that transforms its quantity" do
    assert_raises(PlanPriceBinding::Mismatch) { bind(stripe_price(transform_quantity: { divide_by: 10, round: "down" })) }
    assert_equal "price_custom_monthly", @custom_plan.reload.stripe_monthly_price_id
  end

  test "refuses a price another plan already has" do
    @pro_plan.update!(stripe_annual_price_id: "price_new")

    error = assert_raises(PlanPriceBinding::Mismatch) { bind(stripe_price) }
    assert_includes error.message, "already belongs to the pro plan"
  end

  test "refuses to replace a price that subscriptions still pay" do
    subscribe(create_account(owner: create_user), price_id: "price_custom_monthly", status: "past_due")

    error = assert_raises(PlanPriceBinding::Mismatch) { bind(stripe_price) }
    assert_includes error.message, "has subscriptions at its current monthly price"
    assert_equal "price_custom_monthly", @custom_plan.reload.stripe_monthly_price_id
  end

  test "a live key accepts only a live price" do
    assert_raises(PlanPriceBinding::Mismatch) { bind(stripe_price, key: "sk_live_abc") }
    bind(stripe_price(livemode: true), key: "sk_live_abc")
    assert_equal "price_new", @custom_plan.reload.stripe_monthly_price_id
  end
end
