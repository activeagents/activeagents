# frozen_string_literal: true

require "test_helper"
require_relative "../support/billing_helpers"

class PlanOfferTest < ActiveSupport::TestCase
  include BillingHelpers

  setup do
    create_billing_plans
    @owner = create_user
    @account = create_account(owner: @owner)
  end

  test "a token round-trips to the same workspace, plan and billing start" do
    starts_on = 30.days.from_now.to_date
    offer = PlanOffer.issue(account: @account, plan: @custom_plan, billing_starts_on: starts_on)
    found = PlanOffer.find!(offer.token)

    assert_equal @account, found.account
    assert_equal @custom_plan, found.plan
    assert_equal "price_custom_monthly", found.price_id
    assert_equal starts_on, found.billing_cycle_anchor.to_date
    assert found.redeemable_by?(@owner)
    assert_not found.redeemable_by?(create_user)
    assert_includes offer.url, "/plan_offer?token="
  end

  test "a tampered, expired or foreign-purpose token is refused" do
    offer = PlanOffer.issue(account: @account, plan: @custom_plan, expires_in: 1.day)

    assert_raises(PlanOffer::Invalid) { PlanOffer.find!(offer.token.reverse) }
    assert_raises(PlanOffer::Invalid) { PlanOffer.find!(nil) }
    other = Rails.application.message_verifier("other").generate({ "account_id" => @account.id }, purpose: "plan_offer")
    assert_raises(PlanOffer::Invalid) { PlanOffer.find!(other) }
    travel 2.days do
      assert_raises(PlanOffer::Invalid) { PlanOffer.find!(offer.token) }
    end
  end

  test "an offer stops working when its plan is deactivated or loses its price" do
    offer = PlanOffer.issue(account: @account, plan: @custom_plan)

    @custom_plan.update!(stripe_monthly_price_id: nil)
    assert_raises(PlanOffer::Invalid) { PlanOffer.find!(offer.token) }

    @custom_plan.update!(stripe_monthly_price_id: "price_custom_monthly", active: false)
    assert_raises(PlanOffer::Invalid) { PlanOffer.find!(offer.token) }
  end

  test "issuing refuses a plan without a price, an unknown interval or a past start" do
    assert_raises(PlanOffer::Invalid) { PlanOffer.issue(account: @account, plan: @custom_plan, interval: "annual") }
    assert_raises(PlanOffer::Invalid) { PlanOffer.issue(account: @account, plan: @custom_plan, interval: "weekly") }
    assert_raises(PlanOffer::Invalid) { PlanOffer.issue(account: @account, plan: @custom_plan, billing_starts_on: Date.yesterday) }
  end

  test "a billing start that has arrived bills at checkout instead" do
    offer = PlanOffer.issue(account: @account, plan: @custom_plan, billing_starts_on: 2.days.from_now.to_date)

    travel 3.days do
      assert_nil PlanOffer.find!(offer.token).billing_cycle_anchor
    end
  end
end
