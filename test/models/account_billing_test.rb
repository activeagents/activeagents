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

    assert_equal "custom", @account.current_plan.slug
    assert_equal(-1, @account.effective_trace_limit)
    assert_equal(-1, @account.effective_agent_runs_limit)
    assert_equal(-1, @account.seat_limit)
    assert_equal 400.days, @account.trace_retention
    assert @account.can_ingest_traces?
  end

  test "a plan without limits keeps the slug tables" do
    subscribe(@account, price_id: "price_pro_monthly")

    assert_equal Account::TRACE_LIMITS["pro"], @account.effective_trace_limit
    assert_equal Account::TRACE_RETENTION["pro"], @account.trace_retention
  end

  test "a subscription to a price no plan names reads as Pro and is reported, never Free" do
    subscribe(@account, price_id: "price_nobody_knows")
    reports = []
    subscriber = Class.new { define_method(:report) { |error, **| reports << error } }.new
    Rails.error.subscribe(subscriber)

    assert_equal "pro", @account.current_plan.slug
    assert_equal Account::TRACE_RETENTION["pro"], @account.trace_retention
    assert reports.any? { |error| error.is_a?(Account::UnknownPrice) }
  ensure
    Rails.error.unsubscribe(subscriber) if subscriber
  end

  test "a past_due subscription keeps its plan while Stripe retries the payment" do
    subscribe(@account, price_id: "price_custom_monthly", status: "past_due")

    assert @account.subscribed?
    assert_equal "custom", @account.current_plan.slug
    assert_not @account.paid_subscriber?, "past_due is entitled, not paid up"
  end

  test "a canceled or unpaid subscription ends the plan" do
    subscribe(@account, price_id: "price_custom_monthly", status: "unpaid")

    assert_not @account.subscribed?
    assert_equal "free", @account.current_plan.slug
  end

  test "retention keeps the lapsed plan's window for the grace period, then drops" do
    subscribe(@account, price_id: "price_custom_monthly", status: "canceled", ends_at: 2.days.ago)

    assert_equal "free", @account.current_plan.slug
    assert_equal 400.days, @account.trace_retention

    travel Account::RETENTION_GRACE do
      assert_equal Account::TRACE_RETENTION["free"], @account.trace_retention
    end
  end

  test "plan limits reject unknown keys and non-integers" do
    plan = Plan.new(name: "X", slug: "x", limits: { "traces" => "lots", "bogus" => 1 })

    assert_not plan.valid?
    assert_includes plan.errors[:limits].join, "unknown keys: bogus"
    assert_includes plan.errors[:limits].join, "whole numbers"
  end
end
