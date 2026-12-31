# frozen_string_literal: true

# Plans and Stripe-processor subscriptions for billing tests, with no Stripe
# calls. Every name and figure here is made up.
module BillingHelpers
  def create_billing_plans
    @free_plan = Plan.create!(name: "Free", slug: "free", price_cents: 0, included_seats: 1)
    @pro_plan = Plan.create!(name: "Pro", slug: "pro", price_cents: 9900, included_seats: 5,
      stripe_monthly_price_id: "price_pro_monthly")
    @custom_plan = Plan.create!(name: "Example", slug: "example", listed: false, price_cents: 10_000,
      included_seats: -1, stripe_monthly_price_id: "price_custom_monthly",
      limits: { "agent_runs" => -1, "traces" => -1, "retention_days" => 90 })
  end

  def subscribe(account, price_id:, status: "active", ends_at: nil, **attributes)
    customer = account.pay_customers.find_or_create_by!(processor: "stripe") do |created|
      created.processor_id = "cus_#{SecureRandom.hex(6)}"
      created.default = true
    end
    customer.subscriptions.create!(name: "default", processor_id: "sub_#{SecureRandom.hex(6)}",
      processor_plan: price_id, status: status, ends_at: ends_at, **attributes)
  end

  # Collects what is reported to Rails.error while the block runs.
  def capture_error_reports
    reports = []
    subscriber = Class.new { define_method(:report) { |error, **| reports << error } }.new
    Rails.error.subscribe(subscriber)
    yield reports
  ensure
    Rails.error.unsubscribe(subscriber)
  end
end
