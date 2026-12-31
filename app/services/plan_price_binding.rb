# Records a Stripe price on a plan row after checking that Stripe agrees with
# the plan: an active, recurring, licensed USD price for the plan's amount
# and interval, in the mode (test or live) of the configured key. This is how
# an unlisted plan gets its price; it only reads from Stripe.
class PlanPriceBinding
  class Mismatch < StandardError; end

  STRIPE_INTERVALS = { "monthly" => "month", "annual" => "year" }.freeze

  def initialize(plan:, interval:, price_id:, api_key: Stripe.api_key, client: nil)
    @plan = plan
    @interval = interval.to_s
    @price_id = price_id.to_s
    @api_key = api_key.to_s
    @client = client || Stripe::StripeClient.new(@api_key)
  end

  def bind!
    check!(STRIPE_INTERVALS.key?(@interval), "INTERVAL must be monthly or annual")
    check!(@price_id.match?(/\Aprice_[A-Za-z0-9]+\z/), "PRICE_ID must be a Stripe price ID")
    check!(@api_key.match?(/\A[rs]k_(test|live)_/), "A Stripe secret or restricted key is required")

    price = @client.execute_request(:get, "/v1/prices/#{@price_id}").first.data
    amount = @interval == "annual" ? @plan.annual_price_cents : @plan.price_cents
    check!(price[:livemode] == @api_key.include?("_live_"), "The price's mode does not match the Stripe key's")
    check!(price[:active] == true, "The price is archived")
    check!(price[:currency] == "usd", "The price is not in USD")
    check!(price[:type] == "recurring" && price[:billing_scheme] == "per_unit", "The price is not a recurring per-unit price")
    check!(price.dig(:recurring, :usage_type) == "licensed", "The price is metered; the plan's base price must be licensed")
    check!(price.dig(:recurring, :interval) == STRIPE_INTERVALS[@interval] && price.dig(:recurring, :interval_count) == 1,
      "The price does not bill every #{STRIPE_INTERVALS[@interval]}")
    check!(price[:unit_amount] == amount, "The price is #{price[:unit_amount]} cents; #{@plan.slug} is #{amount}")
    # One unit must bill the whole amount: a quantity transformation can round a quantity of 1 down to nothing.
    check!(price[:transform_quantity].blank?, "The price transforms its quantity; the plan's price must bill one unit as is")
    check_ownership!

    @plan.update!(column => @price_id)
    { plan: @plan.slug, interval: @interval, price_id: @price_id, livemode: price[:livemode] }
  rescue Stripe::StripeError => error
    # Error bodies can contain request data; keep credentials out of job logs.
    raise Mismatch, "Stripe request failed (#{error.class.name}, HTTP #{error.http_status})"
  end

  private

  def column
    @interval == "annual" ? :stripe_annual_price_id : :stripe_monthly_price_id
  end

  # A subscription is matched to its plan by price alone, so a price belongs
  # to one plan, and a plan's price is not replaced while subscriptions still
  # pay the old one: they would stop resolving to the plan.
  def check_ownership!
    taken = Plan.where.not(id: @plan.id)
      .where("stripe_monthly_price_id = :id OR stripe_annual_price_id = :id", id: @price_id).pick(:slug)
    check!(taken.nil?, "The price already belongs to the #{taken} plan")

    current = @plan[column]
    return if current.blank? || current == @price_id
    check!(!Pay::Subscription.where(processor_plan: current).exists?,
      "#{@plan.slug} has subscriptions at its current #{@interval} price #{current}; create a plan with a new slug for the new price")
  end

  def check!(condition, message)
    raise Mismatch, message unless condition
  end
end
