require "test_helper"
require_relative "../support/stripe_api_helpers"

class StagingProBillingTest < ActiveSupport::TestCase
  include StripeApiHelpers

  class FakeStripe
    attr_accessor :livemode, :account_id, :fail_annual
    attr_reader :products, :prices, :writes, :reads

    def initialize
      @livemode = false
      @account_id = "acct_sandbox"
      @products = []
      @prices = []
      @writes = []
      @reads = []
    end

    # Mirrors Stripe::StripeClient#raw_request: the request options carry the
    # idempotency key, and the result is a Stripe::StripeResponse whose data
    # is the parsed body. The real client is exercised over stubbed HTTP below.
    def raw_request(method, path, params: {}, opts: {})
      if method == :post
        @writes << [ path, params, opts ]
        if path == "/v1/products"
          data = params.merge(active: true, livemode: false)
          @products << data
        else
          raise Stripe::APIConnectionError, "Simulated outage" if fail_annual && params.dig(:recurring, :interval) == "year"
          data = params.merge(id: "price_#{@prices.size + 1}", active: true, livemode: false,
            type: "recurring", billing_scheme: "per_unit",
            recurring: params[:recurring].merge(interval_count: 1, usage_type: "licensed"))
          @prices << data
        end
      else
        @reads << [ path, params ]
        data = case path
        when "/v1/balance" then { livemode: livemode }
        when "/v1/account" then { id: account_id }
        when "/v1/products" then { data: products.select { |product| product[:active] }, has_more: false }
        when "/v1/prices"
          selected = prices.select do |price|
            (!params[:product] || params[:product] == price[:product]) &&
              (!params[:lookup_keys] || params[:lookup_keys].include?(price[:lookup_key])) &&
              (!params[:active] || price[:active])
          end
          { data: selected, has_more: false }
        else
          (products + prices).find { |record| path.end_with?("/#{record[:id]}") } || raise("Unexpected request #{path}")
        end
      end
      Stripe::StripeResponse.new.tap { |response| response.data = data }
    end
  end

  setup do
    @plan = Plan.create!(slug: "pro", name: "ActiveAgent.PRO", price_cents: 9900, annual_price_cents: 99_500, trial_days: 14)
    @stripe = FakeStripe.new
    @env = ENV.to_h.slice("STRIPE_PRO_MONTHLY_PRICE_ID", "STRIPE_PRO_ANNUAL_PRICE_ID")
    ENV.delete("STRIPE_PRO_MONTHLY_PRICE_ID")
    ENV.delete("STRIPE_PRO_ANNUAL_PRICE_ID")
  end

  teardown do
    %w[STRIPE_PRO_MONTHLY_PRICE_ID STRIPE_PRO_ANNUAL_PRICE_ID].each { |key| ENV[key] = @env[key] }
  end

  def provision(**overrides)
    StagingProBilling.new(**{
      expected_account_id: "acct_sandbox", api_key: "sk_test_example", pay_key: "sk_test_example",
      database_name: "activeagents_staging", client: @stripe
    }.merge(overrides)).configure!
  end

  test "creates only Pro and reuses prices on repeated setup and after database IDs are lost" do
    enterprise = Plan.create!(slug: "enterprise", name: "Enterprise", stripe_monthly_price_id: "price_unchanged")
    first = provision
    assert_equal first, provision
    @plan.update!(stripe_monthly_price_id: nil, stripe_annual_price_id: nil)
    assert_equal first, provision

    assert_equal 1, @stripe.products.size
    assert_equal [ 9900, 99_500 ], @stripe.prices.map { |price| price[:unit_amount] }
    assert_equal 3, @stripe.writes.size
    assert @stripe.writes.all? { |_, _, opts| opts[:idempotency_key].present? }
    assert_equal false, first[:livemode]
    assert_equal 14, @plan.reload.trial_days
    assert_equal "price_unchanged", enterprise.reload.stripe_monthly_price_id
  end

  # The fake above cannot tell whether the service reads what stripe-ruby
  # really returns, so this one goes through Stripe::StripeClient itself.
  test "provisions through the real Stripe client: parsed responses, form bodies and idempotency keys" do
    stub_stripe(:get, "/v1/balance", { object: "balance", livemode: false })
    stub_stripe(:get, "/v1/account", { id: "acct_sandbox", object: "account" })
    stub_stripe(:get, "/v1/prices", { object: "list", data: [], has_more: false })
    stub_stripe(:get, "/v1/products", { object: "list", data: [], has_more: false })
    product = stub_stripe(:post, "/v1/products") do |request|
      sent = Rack::Utils.parse_nested_query(request.body)
      stripe_json({ id: sent.fetch("id"), object: "product", active: true, livemode: false, metadata: sent.fetch("metadata") })
    end
    created = 0
    price = stub_stripe(:post, "/v1/prices") do |request|
      sent = Rack::Utils.parse_nested_query(request.body)
      stripe_json({ id: "price_http#{created += 1}", object: "price", active: true, livemode: false, currency: "usd",
        product: sent.fetch("product"), unit_amount: sent.fetch("unit_amount").to_i, type: "recurring",
        billing_scheme: "per_unit", transform_quantity: nil,
        recurring: { interval: sent.dig("recurring", "interval"), interval_count: 1, usage_type: "licensed" } })
    end

    result = provision(client: nil)

    assert_equal "acct_sandbox", result[:stripe_account]
    assert_equal [ "price_http1", "price_http2" ], [ result[:stripe_monthly_price_id], result[:stripe_annual_price_id] ]
    assert_equal "price_http1", @plan.reload.stripe_monthly_price_id
    assert_requested product.with(headers: { "Idempotency-Key" => "activeagents_staging_pro-v1" }), times: 1
    assert_requested price.with(headers: { "Idempotency-Key" => /\Aactiveagents_staging_pro_(monthly|annual)_usd_/ }), times: 2
  end

  test "a Stripe error from the real client is reported without the response body" do
    stub_stripe(:get, "/v1/balance", { error: { type: "invalid_request_error", message: "Invalid API Key: sk_test_secret" } }, status: 401)

    error = assert_raises(StagingProBilling::ConfigurationError) { provision(client: nil) }
    assert_equal "Stripe request failed (Stripe::AuthenticationError, HTTP 401)", error.message
  end

  test "rejects live keys, mismatched keys, missing account, and production before any API call" do
    [ { api_key: "sk_live_example" }, { pay_key: "sk_test_other" },
      { expected_account_id: nil }, { database_name: "activeagents_production" } ].each do |overrides|
      assert_raises(StagingProBilling::ConfigurationError) { provision(**overrides) }
    end
    assert_empty @stripe.reads
    assert_empty @stripe.writes
  end

  test "requires remote livemode false and the expected account before writes" do
    @stripe.livemode = true
    assert_raises(StagingProBilling::ConfigurationError) { provision }
    @stripe.livemode = false
    @stripe.account_id = "acct_other"
    assert_raises(StagingProBilling::ConfigurationError) { provision }
    assert_empty @stripe.writes
    assert_nil @plan.reload.stripe_monthly_price_id
  end

  test "refuses a changed trial or amount" do
    @plan.update!(trial_days: 0)
    assert_raises(StagingProBilling::ConfigurationError) { provision }
    @plan.update!(trial_days: 14, price_cents: 1)
    assert_raises(StagingProBilling::ConfigurationError) { provision }
    assert_empty @stripe.writes
  end

  test "validates both saved prices before creating or changing anything" do
    provision
    @stripe.writes.clear
    @stripe.prices.last[:unit_amount] = 100
    assert_raises(StagingProBilling::ConfigurationError) { provision }
    assert_empty @stripe.writes
  end

  test "refuses mismatched configured and saved prices" do
    provision
    @stripe.writes.clear
    ENV["STRIPE_PRO_MONTHLY_PRICE_ID"] = "price_other"
    assert_raises(StagingProBilling::ConfigurationError) { provision }
    assert_empty @stripe.writes
  end

  test "recovers a partial remote creation without duplicating products or monthly prices" do
    @stripe.fail_annual = true
    assert_raises(StagingProBilling::ConfigurationError) { provision }
    assert_nil @plan.reload.stripe_monthly_price_id
    @stripe.fail_annual = false
    provision
    assert_equal 1, @stripe.products.size
    assert_equal 2, @stripe.prices.size
    assert_equal "price_1", @plan.reload.stripe_monthly_price_id
  end

  test "reuses matching legacy Pro prices without lookup keys" do
    provision
    @stripe.prices.each { |price| price.delete(:lookup_key) }
    @plan.update!(stripe_monthly_price_id: nil, stripe_annual_price_id: nil)
    @stripe.writes.clear
    provision
    assert_empty @stripe.writes
    assert_equal "price_1", @plan.reload.stripe_monthly_price_id
  end

  test "refuses ambiguous legacy products instead of creating another" do
    @stripe.products.concat([ { id: "prod_1", active: true, metadata: { plan_slug: "pro" } },
      { id: "prod_2", active: true, metadata: { plan_slug: "pro" } } ])
    assert_raises(StagingProBilling::ConfigurationError) { provision }
    assert_empty @stripe.writes
  end

  test "seeds preserve provisioned prices when deployment variables are absent" do
    provision
    capture_io { load Rails.root.join("db/seeds.rb") }
    assert_equal "price_1", @plan.reload.stripe_monthly_price_id
    assert_equal "price_2", @plan.stripe_annual_price_id
  end
end
