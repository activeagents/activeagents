# frozen_string_literal: true

require "test_helper"

class PlanTest < ActiveSupport::TestCase
  test "#pricing_props publishes the price of a self-serve plan" do
    plan = Plan.new(name: "Pro", slug: "pro", price_cents: 9900, annual_price_cents: 99_500)

    assert_equal(
      { price_cents: 9900, price_dollars: 99.0, annual_price_cents: 99_500, annual_price_dollars: 995.0, contact_sales: false },
      plan.pricing_props
    )
  end

  test "#pricing_props publishes no price for Enterprise" do
    plan = Plan.new(name: "Enterprise", slug: "enterprise", price_cents: 26_900, annual_price_cents: 269_000)

    assert_equal(
      { price_cents: nil, price_dollars: nil, annual_price_cents: nil, annual_price_dollars: nil, contact_sales: true },
      plan.pricing_props
    )
    assert plan.paid?, "a contact-sales plan is still a paid plan"
  end
end
