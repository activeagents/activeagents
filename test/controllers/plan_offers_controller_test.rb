# frozen_string_literal: true

require "test_helper"
require_relative "../support/billing_helpers"

class PlanOffersControllerTest < ActionDispatch::IntegrationTest
  include BillingHelpers

  setup do
    create_billing_plans
    @owner = create_user(email: "owner@example.com")
    @account = create_account(owner: @owner, name: "Partner Workspace")
    @offer = PlanOffer.issue(account: @account, plan: @custom_plan, billing_starts_on: 30.days.from_now.to_date)
  end

  def with_checkout_stub(&block)
    calls = []
    original = SubscriptionCheckout.method(:call)
    SubscriptionCheckout.define_singleton_method(:call) { |**kwargs| calls << kwargs; "https://checkout.stripe.test/s" }
    block.call(calls)
  ensure
    SubscriptionCheckout.singleton_class.send(:remove_method, :call)
    SubscriptionCheckout.define_singleton_method(:call, original)
  end

  test "signing in is required, and returns to the offer" do
    get plan_offer_path(token: @offer.token)

    assert_redirected_to new_session_path
  end

  test "the owner sees the offer and continues to checkout with the billing start" do
    sign_in_as(@owner)
    get plan_offer_path(token: @offer.token)

    assert_response :success
    assert_includes response.body, "Custom for Partner Workspace"
    assert_includes response.body, "$750 per month"
    assert_equal "no-store", response.headers["Cache-Control"]

    with_checkout_stub do |calls|
      post plan_offer_path(token: @offer.token)

      assert_redirected_to "https://checkout.stripe.test/s"
      assert_equal @account, calls.last[:account]
      assert_equal "price_custom_monthly", calls.last[:price_id]
      assert_equal @offer.billing_starts_at.to_i, calls.last[:billing_cycle_anchor].to_i
    end
  end

  test "someone other than the workspace owner cannot redeem it" do
    member = create_user
    @account.account_memberships.create!(user: member, role: "admin")
    sign_in_as(member)

    with_checkout_stub do |calls|
      post plan_offer_path(token: @offer.token)

      assert_response :forbidden
      assert_empty calls
    end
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
