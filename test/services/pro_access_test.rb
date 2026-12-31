require "test_helper"
require_relative "../support/pilot_helpers"

class ProAccessTest < ActiveSupport::TestCase
  include PilotHelpers
  include ActiveJob::TestHelper

  setup do
    create_pilot_plans
    @admin = create_user(admin: true)
    @account = create_account(owner: create_user)
    @attributes = { account: @account, actor: @admin, source: "retainer_pilot", reason: "Retainer", review_on: Date.current + 30 }
  end

  test "only verified platform administrators can grant access" do
    assert_raises(ProAccess::NotAuthorized) { ProAccess.grant!(**@attributes.merge(actor: @account.owner)) }
    @admin.update!(email_verified: false)
    assert_raises(ProAccess::NotAuthorized) { ProAccess.grant!(**@attributes) }
    assert_equal 0, ProAccessGrant.count
  end

  test "grant retries and review extensions are idempotent and audited" do
    grant = ProAccess.grant!(**@attributes)
    2.times { ProAccess.grant!(**@attributes) }
    assert_equal 1, ProAccessGrant.count
    assert_equal [ "granted" ], grant.events.pluck(:action)
    ProAccess.grant!(**@attributes.merge(review_on: Date.current + 60))
    ProAccess.grant!(**@attributes.merge(review_on: Date.current + 60))
    assert_equal [ "granted", "updated" ], grant.events.order(:id).pluck(:action)
    assert_equal Date.current + 60, grant.reload.review_on
    assert_equal @admin.id, grant.events.last.actor_id
  end

  test "review dates do not expire access and grants use pro limits without paid status" do
    ProAccess.grant!(**@attributes.merge(review_on: Date.yesterday))
    assert_equal "pro", @account.current_plan.slug
    assert_equal 10_000, @account.effective_agent_runs_limit
    assert_equal 25_000, @account.effective_trace_limit
    assert_equal 14.days, @account.trace_retention
    assert_equal "complimentary_pilot", @account.access_source
    assert_not @account.subscribed?
    assert_not @account.paid_subscriber?
    assert_equal 0, Pay::Subscription.count
    other = create_account(owner: @account.owner)
    assert_equal "free", other.current_plan.slug
  end

  test "a pilot keeps the Pro run cap unless its grant sets an allowance" do
    @account.update!(agent_runs_this_period: Account::USAGE_LIMITS["pro"], usage_period_start: Time.current)
    grant = ProAccess.grant!(**@attributes)
    assert_nil grant.agent_runs_limit
    assert_nil @account.pilot_agent_runs_allowance
    assert_equal 10_000, @account.effective_agent_runs_limit
    assert_equal 10_000, @account.usage_stats[:runs_limit]
    assert_equal 0, @account.agent_runs_remaining
    assert_not @account.can_run_agent?
    # Its own provider key changes nothing: only an explicit allowance does.
    @account.provider_keys.create!(provider: "openai", credential: "sk-test-abc123")
    assert_equal 10_000, @account.effective_agent_runs_limit
    assert_not @account.can_run_agent?
  end

  test "an allowance on the grant raises the run limit and is audited" do
    @account.update!(agent_runs_this_period: Account::USAGE_LIMITS["pro"], usage_period_start: Time.current)
    grant = ProAccess.grant!(**@attributes.merge(agent_runs_limit: "50000"))
    assert_equal 50_000, grant.agent_runs_limit
    assert_equal 50_000, @account.effective_agent_runs_limit
    assert_equal 40_000, @account.agent_runs_remaining
    assert @account.can_run_agent?
    assert_equal 50_000, grant.events.last.details["agent_runs_limit"]
    # The trace quota and retention are not part of the allowance.
    assert_equal 25_000, @account.effective_trace_limit
    assert_equal 14.days, @account.trace_retention

    # A repeated identical save is still a no-op; an allowance below the plan's cap never lowers it.
    assert_no_difference "ProAccessEvent.count" do
      ProAccess.grant!(**@attributes.merge(agent_runs_limit: 50_000))
    end
    ProAccess.grant!(**@attributes.merge(agent_runs_limit: 500))
    assert_equal 10_000, @account.effective_agent_runs_limit

    # A save that states no allowance returns the workspace to the plan's cap.
    ProAccess.grant!(**@attributes.merge(agent_runs_limit: ""))
    assert_nil grant.reload.agent_runs_limit
    assert_equal 10_000, @account.effective_agent_runs_limit
    assert_not @account.can_run_agent?
  end

  test "an unlimited allowance applies only while the workspace has its own provider key" do
    @account.update!(agent_runs_this_period: Account::USAGE_LIMITS["pro"], usage_period_start: Time.current)
    ProAccess.grant!(**@attributes.merge(agent_runs_limit: ProAccessGrant::UNLIMITED_RUNS))
    assert @account.pilot_unlimited_runs_withheld?
    assert_equal 10_000, @account.effective_agent_runs_limit
    assert_not @account.can_run_agent?

    key = @account.provider_keys.create!(provider: "openai", credential: "sk-test-abc123")
    assert_not @account.pilot_unlimited_runs_withheld?
    assert_equal(-1, @account.effective_agent_runs_limit)
    assert_equal Float::INFINITY, @account.agent_runs_remaining
    assert @account.can_run_agent?

    key.destroy!
    assert_equal 10_000, @account.reload.effective_agent_runs_limit
    assert_not @account.can_run_agent?
  end

  test "subscribing never lowers a pilot's run limit and cancelling never raises it" do
    grant = ProAccess.grant!(**@attributes.merge(agent_runs_limit: 50_000))
    create_paid_subscription(@account)
    assert_equal "subscription", @account.access_source
    assert_equal 50_000, @account.effective_agent_runs_limit
    @account.pay_customers.destroy_all
    assert_equal "complimentary_pilot", @account.reload.access_source
    assert_equal 50_000, @account.effective_agent_runs_limit

    # Without an allowance the limit is the Pro cap on both sides of a subscription.
    ProAccess.grant!(**@attributes)
    assert_equal 10_000, @account.effective_agent_runs_limit
    create_paid_subscription(@account)
    assert_equal 10_000, @account.effective_agent_runs_limit

    # An unlimited plan stays unlimited whatever the grant says.
    enterprise = Plan.create!(name: "Enterprise", slug: "enterprise", price_cents: 200_000, stripe_monthly_price_id: "price_enterprise")
    @account.pay_customers.destroy_all
    ProAccess.grant!(**@attributes.merge(agent_runs_limit: 50_000))
    create_paid_subscription(@account.reload, price: enterprise.stripe_monthly_price_id)
    assert_equal(-1, @account.effective_agent_runs_limit)
    assert grant.reload.active?
  end

  test "the allowance ends with the grant" do
    @account.provider_keys.create!(provider: "openai", credential: "sk-test-abc123")
    grant = ProAccess.grant!(**@attributes.merge(agent_runs_limit: ProAccessGrant::UNLIMITED_RUNS, expires_at: 1.day.from_now))
    assert_equal(-1, @account.effective_agent_runs_limit)
    travel 2.days do
      assert_equal 25, @account.reload.effective_agent_runs_limit
      assert_nil @account.pilot_agent_runs_allowance
    end

    ProAccess.grant!(**@attributes.merge(agent_runs_limit: 50_000))
    assert_equal 50_000, @account.reload.effective_agent_runs_limit
    ProAccess.revoke!(grant: grant, actor: @admin)
    assert_equal 25, @account.reload.effective_agent_runs_limit
    # Revoking clears it, so granting again starts from the plan's cap.
    assert_nil grant.reload.agent_runs_limit
    ProAccess.grant!(**@attributes)
    assert_equal 10_000, @account.reload.effective_agent_runs_limit
  end

  test "only an administrator can set an allowance and only a valid one is stored" do
    grant = ProAccess.grant!(**@attributes)
    assert_raises(ProAccess::NotAuthorized) do
      ProAccess.grant!(**@attributes.merge(actor: @account.owner, agent_runs_limit: ProAccessGrant::UNLIMITED_RUNS))
    end
    [ 0, -2, "1.5", 2**31 ].each do |invalid|
      assert_raises(ActiveRecord::RecordInvalid) { ProAccess.grant!(**@attributes.merge(agent_runs_limit: invalid)) }
    end
    assert_nil grant.reload.agent_runs_limit
    assert_equal [ "granted" ], grant.events.pluck(:action)
  end

  test "paid and trial subscriptions win over a grant and survive revocation" do
    enterprise = Plan.create!(name: "Enterprise", slug: "enterprise", price_cents: 200_000, stripe_monthly_price_id: "price_enterprise")
    grant = ProAccess.grant!(**@attributes)
    subscription = create_paid_subscription(@account, price: enterprise.stripe_monthly_price_id)
    assert_equal enterprise, @account.current_plan
    assert @account.paid_subscriber?
    ProAccess.revoke!(grant: grant, actor: @admin)
    assert_equal enterprise, @account.reload.current_plan
    assert_equal "active", subscription.reload.status
    subscription.update!(status: "trialing", trial_ends_at: 3.days.from_now)
    assert_equal "trial", @account.access_source
    assert_not @account.paid_subscriber?
    assert @account.subscribed?
  end

  test "expiration and revocation record once and preserve a retention grace period" do
    grant = ProAccess.grant!(**@attributes.merge(expires_at: 1.day.from_now))
    travel 2.days do
      2.times { ProAccess.expire!(grant) }
      assert_equal "free", @account.reload.current_plan.slug
      assert_equal 14.days, @account.trace_retention
      assert_equal 1, grant.events.where(action: "expired").count
    end
    travel 16.days do
      assert_equal 3.days, @account.reload.trace_retention
    end
    2.times { ProAccess.revoke!(grant: grant, actor: @admin) }
    assert_equal 1, grant.events.where(action: "revoked").count
  end

  test "notice retries send once after successful delivery" do
    grant = ProAccess.grant!(**@attributes)
    event = grant.events.first
    assert_difference "ActionMailer::Base.deliveries.size", 1 do
      2.times { ProAccessNoticeJob.perform_now(event.id) }
    end
    assert event.reload.notified_at?
    assert_includes ActionMailer::Base.deliveries.last.text_part.body.decoded, "No automatic charge"
  end
end
