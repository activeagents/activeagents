# frozen_string_literal: true

require "test_helper"
require "rake"

class BillingRakeTest < ActiveSupport::TestCase
  KEYS = %w[SLUG NAME PRICE_CENTS ANNUAL_PRICE_CENTS SEATS LIMITS FEATURES_FROM REACTIVATE
    ACCOUNT_ID PLAN INTERVAL BILLING_STARTS_ON EXPIRES_IN_DAYS OFFER_ID].freeze

  setup do
    Rails.application.load_tasks unless Rake::Task.task_defined?("billing:create_plan")
    Plan.create!(name: "Enterprise", slug: "enterprise", price_cents: 20_000, features: { "sso" => true })
    Plan.create!(name: "Pro", slug: "pro", price_cents: 9900, features: { "sso" => false })
  end

  # Runs a billing task with exactly +env+ set, and returns what it printed.
  def run_task(name, env)
    previous = ENV.to_h.slice(*KEYS)
    KEYS.each { |key| ENV.delete(key) }
    env.each { |key, value| ENV[key] = value }
    output, = capture_io { Rake::Task["billing:#{name}"].execute }
    output
  ensure
    KEYS.each { |key| ENV.delete(key) }
    previous.each { |key, value| ENV[key] = value }
  end

  def create_plan(env)
    run_task("create_plan", env)
  end

  def create_sample_plan
    create_plan("SLUG" => "sample", "NAME" => "Sample", "PRICE_CENTS" => "10000", "SEATS" => "10",
      "ANNUAL_PRICE_CENTS" => "100000", "LIMITS" => '{"traces":-1,"retention_days":90}')
    Plan.find_by!(slug: "sample")
  end

  test "creates an unlisted, active plan with its limits and the Enterprise features" do
    plan = create_sample_plan

    assert_not plan.listed?
    assert plan.active?
    assert_equal [ 10_000, 100_000, 10 ], plan.values_at(:price_cents, :annual_price_cents, :included_seats)
    assert_equal({ "traces" => -1, "retention_days" => 90 }, plan.limits)
    assert plan.feature?("sso")
  end

  test "a rerun changes only what is passed" do
    create_sample_plan
    create_plan("SLUG" => "sample", "NAME" => "Sample Plan")

    plan = Plan.find_by!(slug: "sample")
    assert_equal "Sample Plan", plan.name
    assert_equal [ 10_000, 100_000, 10 ], plan.values_at(:price_cents, :annual_price_cents, :included_seats)
    assert_equal({ "traces" => -1, "retention_days" => 90 }, plan.limits)
    assert plan.feature?("sso")

    create_plan("SLUG" => "sample", "SEATS" => "20", "FEATURES_FROM" => "pro")
    plan.reload
    assert_equal 20, plan.included_seats
    assert_not plan.feature?("sso")
    assert_equal({ "traces" => -1, "retention_days" => 90 }, plan.limits)
  end

  test "a rerun leaves a deactivated plan inactive unless reactivation is asked for" do
    plan = create_sample_plan
    plan.update!(active: false)

    capture_io { create_plan("SLUG" => "sample", "NAME" => "Sample Plan") }
    assert_not plan.reload.active?, "withdrawn offers must not come back because a name was fixed"
    assert_equal "Sample Plan", plan.name

    create_plan("SLUG" => "sample", "REACTIVATE" => "1")
    assert plan.reload.active?
  end

  test "the price of a plan with a bound Stripe price cannot be changed" do
    plan = create_sample_plan
    create_plan("SLUG" => "sample", "PRICE_CENTS" => "12000")
    assert_equal 12_000, plan.reload.price_cents, "free to change until a price is bound"

    plan.update!(stripe_monthly_price_id: "price_sample_monthly")
    assert_raises(SystemExit) { capture_io { create_plan("SLUG" => "sample", "PRICE_CENTS" => "15000") } }
    assert_equal 12_000, plan.reload.price_cents
    create_plan("SLUG" => "sample", "PRICE_CENTS" => "12000", "NAME" => "Same Price")
    assert_equal "Same Price", plan.reload.name
  end

  test "refuses to change a listed plan, save bad limits, or create a plan without a name and price" do
    capture_io do
      assert_raises(SystemExit) { create_plan("SLUG" => "enterprise", "NAME" => "Changed", "PRICE_CENTS" => "1") }
      assert_equal "Enterprise", Plan.find_by!(slug: "enterprise").name

      assert_raises(SystemExit) do
        create_plan("SLUG" => "sample", "NAME" => "Sample", "PRICE_CENTS" => "10000", "LIMITS" => '{"seats":3}')
      end
      assert_raises(SystemExit) do
        create_plan("SLUG" => "sample", "NAME" => "Sample", "PRICE_CENTS" => "10000", "LIMITS" => '{"retention_days":-1}')
      end
      assert_raises(SystemExit) { create_plan("SLUG" => "sample", "PRICE_CENTS" => "10000") }
      assert_raises(SystemExit) { create_plan("SLUG" => "sample", "NAME" => "Sample") }
    end
    assert_nil Plan.find_by(slug: "sample")
  end

  test "offer_link records an offer, offers lists it and revoke_offer withdraws it" do
    plan = create_sample_plan
    plan.update!(stripe_monthly_price_id: "price_sample_monthly")
    account = create_account(owner: create_user)

    output = run_task("offer_link", "ACCOUNT_ID" => account.id.to_s, "PLAN" => "sample", "EXPIRES_IN_DAYS" => "7")
    offer = PlanOffer.sole
    token = Rack::Utils.parse_query(URI(output[/PLAN_OFFER_URL (\S+)/, 1]).query).fetch("token")
    assert_equal offer, PlanOffer.find!(token)
    assert_equal [ account, plan, "monthly", 10_000 ], [ offer.account, offer.plan, offer.interval, offer.price_cents ]
    assert_in_delta 7.days.from_now, offer.expires_at, 60.0

    listed = run_task("offers", "ACCOUNT_ID" => account.id.to_s)
    assert_includes listed, %("id":#{offer.id})
    assert_includes listed, %("status":"outstanding")

    assert_includes run_task("revoke_offer", "OFFER_ID" => offer.id.to_s), %("status":"revoked")
    assert_raises(PlanOffer::Invalid) { PlanOffer.find!(token) }
    assert plan.reload.active?
  end

  test "offer_link refuses a link that lasts too long or a billing start too far away" do
    plan = create_sample_plan
    plan.update!(stripe_monthly_price_id: "price_sample_monthly")
    account = create_account(owner: create_user)
    base = { "ACCOUNT_ID" => account.id.to_s, "PLAN" => "sample" }

    capture_io do
      assert_raises(SystemExit) { run_task("offer_link", base.merge("EXPIRES_IN_DAYS" => "365")) }
      assert_raises(SystemExit) { run_task("offer_link", base.merge("EXPIRES_IN_DAYS" => "soon")) }
      assert_raises(SystemExit) { run_task("offer_link", base.merge("BILLING_STARTS_ON" => 3.months.from_now.to_date.iso8601)) }
    end
    assert_equal 0, PlanOffer.count
  end
end
