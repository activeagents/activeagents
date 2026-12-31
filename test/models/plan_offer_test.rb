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

  test "a token round-trips to the stored offer: workspace, plan, price and billing start" do
    starts_on = 2.weeks.from_now.to_date
    offer = PlanOffer.issue(account: @account, plan: @custom_plan, billing_starts_on: starts_on)
    found = PlanOffer.find!(offer.token)

    assert_equal offer, found
    assert_equal @account, found.account
    assert_equal @custom_plan, found.plan
    assert_equal "price_custom_monthly", found.price_id
    assert_equal 10_000, found.price_cents
    assert_equal starts_on, found.billing_cycle_anchor.to_date
    assert_equal "outstanding", found.status
    assert found.redeemable_by?(@owner)
    assert_not found.redeemable_by?(create_user)
    assert_includes offer.url, "/plan_offer?token="
  end

  test "a tampered, expired or foreign-purpose token is refused" do
    offer = PlanOffer.issue(account: @account, plan: @custom_plan, expires_in: 1.day)

    assert_raises(PlanOffer::Invalid) { PlanOffer.find!(offer.token.reverse) }
    assert_raises(PlanOffer::Invalid) { PlanOffer.find!(nil) }
    assert_raises(PlanOffer::Invalid) { PlanOffer.find!([ offer.token ]) }
    other = Rails.application.message_verifier("other").generate({ "offer_id" => offer.id }, purpose: "plan_offer")
    assert_raises(PlanOffer::Invalid) { PlanOffer.find!(other) }
    unscoped = Rails.application.message_verifier("plan_offer").generate({ "offer_id" => offer.id })
    assert_raises(PlanOffer::Invalid) { PlanOffer.find!(unscoped) }
    travel 2.days do
      assert_raises(PlanOffer::Invalid) { PlanOffer.find!(offer.token) }
    end
  end

  test "a token whose own expiry is later than the stored one still expires with the record" do
    offer = PlanOffer.issue(account: @account, plan: @custom_plan, expires_in: 10.days)
    token = offer.token
    offer.update!(expires_at: 1.day.from_now)

    travel 2.days do
      assert_raises(PlanOffer::Invalid) { PlanOffer.find!(token) }
    end
  end

  test "one offer can be revoked without touching the plan or its other offers" do
    wrong = PlanOffer.issue(account: @account, plan: @custom_plan)
    other_account = create_account(owner: create_user)
    kept = PlanOffer.issue(account: other_account, plan: @custom_plan)

    wrong.revoke!

    error = assert_raises(PlanOffer::Invalid) { PlanOffer.find!(wrong.token) }
    assert_equal "This offer is no longer available.", error.message
    assert_equal "revoked", wrong.reload.status
    assert_equal kept, PlanOffer.find!(kept.token)
    assert @custom_plan.reload.active?
    assert_equal [ kept ], PlanOffer.outstanding.to_a
  end

  test "an offer is used once: a subscription started after it was issued closes it for good" do
    offer = PlanOffer.issue(account: @account, plan: @custom_plan)
    assert_equal offer, PlanOffer.find!(offer.token), "opening the link, or abandoning checkout, does not use it"

    subscription = subscribe(@account, price_id: "price_custom_monthly")
    assert_raises(PlanOffer::Invalid) { PlanOffer.find!(offer.token) }
    assert_equal "redeemed", offer.reload.status
    assert_in_delta subscription.created_at, offer.redeemed_at, 1.0

    # Cancelling during the unbilled period does not reopen the same terms.
    subscription.update!(status: "canceled", ends_at: Time.current)
    assert_not @account.subscribed?
    assert_raises(PlanOffer::Invalid) { PlanOffer.find!(offer.token) }
  end

  test "a subscription that ended before the offer was issued does not use it" do
    subscribe(@account, price_id: "price_pro_monthly", status: "canceled", ends_at: 2.days.ago, created_at: 40.days.ago)
    offer = PlanOffer.issue(account: @account, plan: @custom_plan)

    assert_equal offer, PlanOffer.find!(offer.token)
  end

  test "an offer stops working when its plan is deactivated, loses its price or is bound to another price" do
    offer = PlanOffer.issue(account: @account, plan: @custom_plan)

    @custom_plan.update!(stripe_monthly_price_id: nil)
    assert_raises(PlanOffer::Invalid) { PlanOffer.find!(offer.token) }

    @custom_plan.update!(stripe_monthly_price_id: "price_other_amount")
    assert_raises(PlanOffer::Invalid) { PlanOffer.find!(offer.token) }

    @custom_plan.update!(stripe_monthly_price_id: "price_custom_monthly", active: false)
    assert_raises(PlanOffer::Invalid) { PlanOffer.find!(offer.token) }

    @custom_plan.update!(active: true)
    assert_equal offer, PlanOffer.find!(offer.token)
  end

  test "issuing refuses a plan without a price, an unknown interval or a past start" do
    assert_raises(PlanOffer::Invalid) { PlanOffer.issue(account: @account, plan: @custom_plan, interval: "annual") }
    assert_raises(PlanOffer::Invalid) { PlanOffer.issue(account: @account, plan: @custom_plan, interval: "weekly") }
    assert_raises(PlanOffer::Invalid) { PlanOffer.issue(account: @account, plan: @custom_plan, billing_starts_on: Date.yesterday) }
    assert_equal 0, PlanOffer.count
  end

  test "issuing refuses a billing start more than one billing period away" do
    travel_to Time.utc(2030, 1, 30, 12) do
      assert_raises(PlanOffer::Invalid) do
        PlanOffer.issue(account: @account, plan: @custom_plan, billing_starts_on: Date.new(2030, 3, 2))
      end
      assert PlanOffer.issue(account: @account, plan: @custom_plan, billing_starts_on: Date.new(2030, 2, 28))

      @custom_plan.update!(annual_price_cents: 100_000, stripe_annual_price_id: "price_custom_annual")
      assert PlanOffer.issue(account: @account, plan: @custom_plan, interval: "annual", billing_starts_on: Date.new(2030, 9, 1))
      assert_raises(PlanOffer::Invalid) do
        PlanOffer.issue(account: @account, plan: @custom_plan, interval: "annual", billing_starts_on: Date.new(2031, 2, 1))
      end
    end
  end

  test "issuing refuses a link that never expires or outlives the maximum" do
    assert_raises(PlanOffer::Invalid) { PlanOffer.issue(account: @account, plan: @custom_plan, expires_in: 0.days) }
    assert_raises(PlanOffer::Invalid) { PlanOffer.issue(account: @account, plan: @custom_plan, expires_in: PlanOffer::MAX_EXPIRY + 1.day) }
    assert PlanOffer.issue(account: @account, plan: @custom_plan, expires_in: PlanOffer::MAX_EXPIRY)
  end

  test "a billing start that has arrived bills at checkout instead" do
    offer = PlanOffer.issue(account: @account, plan: @custom_plan, billing_starts_on: 2.days.from_now.to_date)

    travel 3.days do
      assert_nil PlanOffer.find!(offer.token).billing_cycle_anchor
    end
  end

  test "deleting a workspace takes its offers with it" do
    PlanOffer.issue(account: @account, plan: @custom_plan)

    assert_difference -> { PlanOffer.count }, -1 do
      @account.destroy!
    end
  end
end
