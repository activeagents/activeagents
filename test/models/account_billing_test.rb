# frozen_string_literal: true

require "test_helper"
require_relative "../support/billing_helpers"

class AccountBillingTest < ActiveSupport::TestCase
  include BillingHelpers

  setup do
    create_billing_plans
    @account = create_account(owner: create_user)
  end

  test "a plan row's limits override the slug tables" do
    subscribe(@account, price_id: "price_custom_monthly")

    assert_equal "example", @account.current_plan.slug
    assert_equal(-1, @account.effective_trace_limit)
    assert_equal(-1, @account.effective_agent_runs_limit)
    assert_equal(-1, @account.seat_limit)
    assert_equal 90.days, @account.trace_retention
    assert @account.can_ingest_traces?
  end

  test "a plan without limits keeps the slug tables" do
    subscribe(@account, price_id: "price_pro_monthly")

    assert_equal Account::TRACE_LIMITS["pro"], @account.effective_trace_limit
    assert_equal Account::TRACE_RETENTION["pro"], @account.trace_retention
  end

  # The founder price and payment links: no plan row lists the price, and the
  # subscription's metadata names the plan.
  test "a subscription whose plan is known only through its metadata resolves to that plan" do
    Plan.create!(name: "Enterprise", slug: "enterprise", price_cents: 20_000, included_seats: -1)
    subscribe(@account, price_id: "price_listed_on_no_plan", metadata: { "plan_slug" => "enterprise" })

    capture_error_reports do |reports|
      assert_equal "enterprise", @account.current_plan.slug
      assert_equal(-1, @account.effective_trace_limit)
      assert_equal(-1, @account.effective_agent_runs_limit)
      assert_equal(-1, @account.seat_limit)
      assert_equal Account::TRACE_RETENTION["enterprise"], @account.trace_retention
      assert_empty reports, "a plan named in metadata is not an unknown price"
    end
  end

  test "a price a plan lists wins over the plan the metadata names" do
    subscribe(@account, price_id: "price_custom_monthly", metadata: { "plan_slug" => "pro" })

    assert_equal "example", @account.current_plan.slug
  end

  test "a lapsed subscription known only through metadata keeps its plan's retention for the grace period" do
    Plan.create!(name: "Enterprise", slug: "enterprise", price_cents: 20_000, included_seats: -1)
    subscribe(@account, price_id: "price_listed_on_no_plan", status: "canceled", ends_at: 2.days.ago,
      metadata: { "plan_slug" => "enterprise" })

    assert_equal "free", @account.current_plan.slug
    assert_equal Account::TRACE_RETENTION["enterprise"], @account.trace_retention
  end

  test "a subscription whose plan cannot be told gets Free's limits, is reported, and keeps its traces" do
    subscribe(@account, price_id: "price_nobody_knows")

    capture_error_reports do |reports|
      assert_equal "free", @account.current_plan.slug
      assert_equal Account::TRACE_LIMITS["free"], @account.effective_trace_limit
      assert_equal Account::USAGE_LIMITS["free"], @account.effective_agent_runs_limit
      assert_equal 1, @account.seat_limit
      assert_equal Account::TRACE_RETENTION["pro"], @account.trace_retention
      assert reports.any? { |error| error.is_a?(Account::UnknownPrice) }
    end
  end

  test "a past_due subscription keeps its plan while Stripe retries the payment" do
    subscribe(@account, price_id: "price_custom_monthly", status: "past_due", current_period_start: 5.days.ago)

    assert @account.subscribed?
    assert_equal "example", @account.current_plan.slug
    assert_not @account.paid_subscriber?, "past_due is entitled, not paid up"
  end

  test "a subscription left past_due beyond the grace period stops conferring its plan" do
    subscribe(@account, price_id: "price_custom_monthly", status: "past_due",
      current_period_start: (Account::PAST_DUE_GRACE + 1.day).ago)

    assert_not @account.subscribed?
    assert_equal "free", @account.current_plan.slug
    assert_equal Account::TRACE_LIMITS["free"], @account.effective_trace_limit
    assert_equal 90.days, @account.trace_retention, "retention still gets its grace period"
  end

  test "the past_due grace period runs out as time passes" do
    subscribe(@account, price_id: "price_custom_monthly", status: "past_due", current_period_start: 1.day.ago)

    assert_equal "example", @account.current_plan.slug
    travel Account::PAST_DUE_GRACE do
      assert_equal "free", @account.current_plan.slug
    end
  end

  test "a subscription in good standing wins over an older past_due one, whatever the row order" do
    subscribe(@account, price_id: "price_pro_monthly", status: "past_due", created_at: 20.days.ago,
      current_period_start: 5.days.ago)
    current = subscribe(@account, price_id: "price_custom_monthly", created_at: 1.day.ago)

    assert_equal current, @account.billing_subscription
    assert_equal "example", @account.current_plan.slug
    assert @account.paid_subscriber?
    assert_equal 90.days, @account.trace_retention
  end

  test "the newest subscription wins among several in good standing" do
    newest = subscribe(@account, price_id: "price_custom_monthly", created_at: 1.day.ago)
    subscribe(@account, price_id: "price_pro_monthly", created_at: 20.days.ago)

    assert_equal newest, @account.billing_subscription
  end

  test "a later checkout that never completed does not shorten a lapsed plan's retention grace" do
    subscribe(@account, price_id: "price_custom_monthly", status: "canceled", ends_at: 1.day.ago, created_at: 40.days.ago)
    subscribe(@account, price_id: "price_pro_monthly", status: "incomplete")
    subscribe(@account, price_id: "price_pro_monthly", status: "canceled", ends_at: 1.hour.ago)

    assert_equal "free", @account.current_plan.slug
    assert_equal 90.days, @account.trace_retention
  end

  test "a checkout that never completed leaves no retention grace of its own" do
    subscribe(@account, price_id: "price_custom_monthly", status: "incomplete_expired")

    assert_equal Account::TRACE_RETENTION["free"], @account.trace_retention
  end

  test "a canceled or unpaid subscription ends the plan" do
    subscribe(@account, price_id: "price_custom_monthly", status: "unpaid")

    assert_not @account.subscribed?
    assert_equal "free", @account.current_plan.slug
  end

  test "retention keeps the lapsed plan's window for the grace period, then drops" do
    subscribe(@account, price_id: "price_custom_monthly", status: "canceled", ends_at: 2.days.ago)

    assert_equal "free", @account.current_plan.slug
    assert_equal 90.days, @account.trace_retention

    travel Account::RETENTION_GRACE do
      assert_equal Account::TRACE_RETENTION["free"], @account.trace_retention
    end
  end

  test "plan limits reject unknown keys and non-integers" do
    plan = Plan.new(name: "X", slug: "x", limits: { "traces" => "lots", "bogus" => 1 })

    assert_not plan.valid?
    assert_includes plan.errors[:limits].join, "unknown keys: bogus"
    assert_includes plan.errors[:limits].join, "traces must be a whole number"
  end

  test "plan limits must be a JSON object" do
    [ [], [ 1 ], "traces", 5 ].each do |limits|
      plan = Plan.new(name: "X", slug: "x", limits: limits)

      assert_not plan.valid?, "#{limits.inspect} must not save"
      assert_includes plan.errors[:limits].join, "must be a JSON object"
      assert_nil plan.limit("traces")
    end
  end

  test "retention_days has no unlimited value: zero or less is refused" do
    [ 0, -1 ].each do |days|
      plan = Plan.new(name: "X", slug: "x", limits: { "retention_days" => days })

      assert_not plan.valid?, "retention_days #{days} must not save"
      assert_includes plan.errors[:limits].join, "retention_days must be a whole number of days, 1 or more"
    end
    assert Plan.new(name: "X", slug: "x", limits: { "retention_days" => 1, "traces" => -1 }).valid?
  end

  test "a stored non-positive retention never becomes a zero or negative window" do
    @custom_plan.update_column(:limits, { "retention_days" => -1 })
    subscribe(@account, price_id: "price_custom_monthly")

    assert_equal Account::TRACE_RETENTION["free"], @account.trace_retention
  end
end
