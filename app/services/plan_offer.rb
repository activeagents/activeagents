# A private, signed link that lets one workspace's owner subscribe to a plan
# (usually an unlisted one) through Stripe Checkout. Nothing is stored: the
# token carries the workspace, plan, billing interval and optional billing
# start date, and expires on its own. Only the workspace's owner can redeem
# it, and only while the plan is active and has a price for the interval.
#
#   PlanOffer.issue(account:, plan: Plan.find_by!(slug: "custom"),
#     billing_starts_on: Date.new(2030, 3, 1)).url
class PlanOffer
  class Invalid < StandardError; end

  DEFAULT_EXPIRY = 14.days
  PURPOSE = "plan_offer"
  INTERVALS = %w[monthly annual].freeze
  # A start date closer than this is dropped and billing starts at checkout:
  # Stripe refuses an anchor that has already passed by the time the
  # customer finishes paying.
  MINIMUM_LEAD = 1.hour

  attr_reader :account, :plan, :interval, :billing_starts_at, :expires_at, :token

  def self.issue(account:, plan:, interval: "monthly", billing_starts_on: nil, expires_in: DEFAULT_EXPIRY)
    raise Invalid, "Unknown billing interval #{interval.inspect}" unless INTERVALS.include?(interval.to_s)
    raise Invalid, "#{plan.slug} is not active" unless plan.active?
    raise Invalid, "#{plan.slug} has no #{interval} Stripe price" if plan.stripe_price_id(interval).blank?
    starts_at = billing_starts_on&.in_time_zone("UTC")&.beginning_of_day
    raise Invalid, "The billing start must be in the future" if starts_at && starts_at <= Time.current

    expires_at = expires_in.from_now
    payload = { "account_id" => account.id, "plan_id" => plan.id, "interval" => interval.to_s,
      "billing_starts_at" => starts_at&.to_i }
    token = verifier.generate(payload, purpose: PURPOSE, expires_at: expires_at)
    new(account: account, plan: plan, interval: interval.to_s, billing_starts_at: starts_at,
      expires_at: expires_at, token: token)
  end

  # The offer a token names, or raises Invalid when it is forged, expired, or
  # its workspace or plan is gone or no longer purchasable.
  def self.find!(token)
    payload = token.present? && verifier.verified(token, purpose: PURPOSE)
    raise Invalid, "This offer is invalid or has expired." unless payload.is_a?(Hash)

    account = Account.find_by(id: payload["account_id"])
    plan = Plan.active.find_by(id: payload["plan_id"])
    interval = payload["interval"]
    unless account && plan && INTERVALS.include?(interval) && plan.stripe_price_id(interval).present?
      raise Invalid, "This offer is no longer available."
    end

    starts_at = payload["billing_starts_at"] && Time.zone.at(payload["billing_starts_at"])
    new(account: account, plan: plan, interval: interval, billing_starts_at: starts_at, token: token)
  end

  def self.verifier
    Rails.application.message_verifier(PURPOSE)
  end
  private_class_method :verifier

  def initialize(account:, plan:, interval:, billing_starts_at:, token:, expires_at: nil)
    @account = account
    @plan = plan
    @interval = interval
    @billing_starts_at = billing_starts_at
    @token = token
    @expires_at = expires_at
  end

  def price_id
    plan.stripe_price_id(interval)
  end

  def price_cents
    interval == "annual" ? plan.annual_price_cents : plan.price_cents
  end

  # The billing anchor to send to Checkout, or nil to start billing now.
  def billing_cycle_anchor
    billing_starts_at if billing_starts_at && billing_starts_at > MINIMUM_LEAD.from_now
  end

  def redeemable_by?(user)
    user.present? && account.owner_id == user.id
  end

  def url(host: default_host)
    Rails.application.routes.url_helpers.plan_offer_url(token: token, host: host, protocol: host_protocol(host))
  end

  private

  def default_host
    ActionMailer::Base.default_url_options[:host] || "localhost:3000"
  end

  def host_protocol(host)
    host.to_s.start_with?("localhost", "127.0.0.1") ? "http" : "https"
  end
end
