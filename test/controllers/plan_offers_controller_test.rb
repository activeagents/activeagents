# frozen_string_literal: true

require "test_helper"
require_relative "../support/billing_helpers"

class PlanOffersControllerTest < ActionDispatch::IntegrationTest
  include BillingHelpers

  setup do
    create_billing_plans
    @owner = create_user(email: "owner@example.com")
    @account = create_account(owner: @owner, name: "Example Workspace")
    @offer = PlanOffer.issue(account: @account, plan: @custom_plan, billing_starts_on: 2.weeks.from_now.to_date)
  end

  def with_checkout_stub(&block)
    calls = []
    original = SubscriptionCheckout.method(:for_offer)
    SubscriptionCheckout.define_singleton_method(:for_offer) { |**kwargs| calls << kwargs; "https://checkout.stripe.test/s" }
    block.call(calls)
  ensure
    SubscriptionCheckout.singleton_class.send(:remove_method, :for_offer)
    SubscriptionCheckout.define_singleton_method(:for_offer, original)
  end

  test "signing in is required, and returns to the offer" do
    get plan_offer_path(token: @offer.token)

    assert_redirected_to new_session_path
  end

  test "the owner sees the offer and continues to checkout on the offer's terms" do
    sign_in_as(@owner)
    get plan_offer_path(token: @offer.token)

    assert_response :success
    assert_includes response.body, "Example for Example Workspace"
    assert_includes response.body, "$100 per month"
    assert_includes response.body, @offer.billing_starts_at.to_date.to_fs(:long)
    assert_equal "no-store", response.headers["Cache-Control"]

    with_checkout_stub do |calls|
      post plan_offer_path(token: @offer.token)

      assert_redirected_to "https://checkout.stripe.test/s"
      assert_equal @offer, calls.last[:offer]
      assert_equal @account, calls.last[:offer].account
      assert_equal "price_custom_monthly", calls.last[:offer].price_id
      assert_equal @offer.billing_starts_at.to_i, calls.last[:offer].billing_cycle_anchor.to_i
    end
  end

  test "a revoked offer shows the unavailable page and starts no checkout" do
    sign_in_as(@owner)
    @offer.revoke!

    with_checkout_stub do |calls|
      get plan_offer_path(token: @offer.token)
      assert_response :gone
      post plan_offer_path(token: @offer.token)
      assert_response :gone
      assert_empty calls
    end
  end

  test "an offer that has been taken up cannot be redeemed again after the subscription ends" do
    sign_in_as(@owner)
    subscribe(@account, price_id: "price_custom_monthly", status: "canceled", ends_at: 1.minute.ago)

    with_checkout_stub do |calls|
      post plan_offer_path(token: @offer.token)

      assert_response :gone
      assert_empty calls
    end
  end

  test "an earlier checkout that cannot be expired stops the offer's instead of standing in for it" do
    sign_in_as(@owner)
    @account.update!(checkout_url: "https://checkout.stripe.test/legacy", checkout_expires_at: 1.hour.from_now)

    post plan_offer_path(token: @offer.token)

    assert_response :conflict
    assert_includes response.body, "still open"
  end

  test "the offer page is found again without the token, as when returning from Stripe" do
    sign_in_as(@owner)
    get plan_offer_path(token: @offer.token)
    get plan_offer_path

    assert_response :success
    assert_includes response.body, "Example for Example Workspace"

    with_checkout_stub do |calls|
      post plan_offer_path(token: @offer.token)
      assert_not_includes calls.last[:cancel_url], "token", "the token is not sent to Stripe"
    end
  end

  test "someone other than the workspace owner can neither redeem the offer nor read its terms" do
    member = create_user
    @account.account_memberships.create!(user: member, role: "admin")
    stranger = create_user
    create_account(owner: stranger)

    [ member, stranger ].each do |user|
      sign_in_as(user)

      with_checkout_stub do |calls|
        get plan_offer_path(token: @offer.token)
        assert_response :forbidden
        assert_not_includes response.body, "Example Workspace"
        assert_not_includes response.body, "$100"

        post plan_offer_path(token: @offer.token)
        assert_response :forbidden
        assert_not_includes response.body, "Example Workspace"
        assert_empty calls
      end
      delete "/session"
    end
  end

  test "a plan cannot be changed while the last payment is outstanding" do
    sign_in_as(@owner)
    subscribe(@account, price_id: "price_custom_monthly", status: "past_due", created_at: 40.days.ago,
      current_period_start: 2.days.ago)

    patch "/subscriptions/change_plan", params: { plan_id: @pro_plan.id }

    assert_redirected_to subscriptions_path
    assert_includes flash[:alert], "still outstanding"
  end

  test "a forged or expired token shows the unavailable page" do
    sign_in_as(@owner)
    get plan_offer_path(token: "forged")
    assert_response :gone

    travel PlanOffer::DEFAULT_EXPIRY + 1.day do
      get plan_offer_path(token: @offer.token)
      assert_response :gone
    end
  end

  test "an unlisted plan is not on the public plans page and cannot be bought there" do
    sign_in_as(@owner)
    get plans_path
    page = JSON.parse(Nokogiri::HTML(response.body).at_css("[data-page]")["data-page"])
    assert_equal %w[free pro], page.dig("props", "plans").map { |plan| plan["slug"] }

    post "/subscriptions/checkout", params: { plan_id: @custom_plan.id }, headers: { "X-Inertia" => "true" }
    assert_response :not_found
  end
end
