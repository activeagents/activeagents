# A private, signed link that lets one workspace's owner subscribe to a plan
# (usually an unlisted one) through Stripe Checkout. Each offer is a row: the
# workspace, plan, billing interval, the Stripe price and amount at the time
# it was issued, an optional billing start date, and when it expires. The
# link carries only the row's signed id.
#
# Only the workspace's owner can redeem it, once, and only while it is
# neither expired nor revoked and the plan is still active at the same
# price. For the one reusable Founders Edition link, see FounderOffer.
#
#   PlanOffer.issue(account:, plan: Plan.find_by!(slug: "example"),
#     billing_starts_on: 2.weeks.from_now.to_date).url
class PlanOffer < ApplicationRecord
  class Invalid < StandardError; end

  DEFAULT_EXPIRY = 14.days
  MAX_EXPIRY = 60.days
  PURPOSE = "plan_offer"
  INTERVALS = %w[monthly annual].freeze
  # A start date closer than this is dropped and billing starts at checkout:
  # Stripe refuses an anchor that has already passed by the time the
  # customer finishes paying.
  MINIMUM_LEAD = 1.hour
  # The furthest billing start an offer may promise: one billing interval
  # from the day it is issued. This is deliberately conservative. Stripe
  # limits how far ahead a new subscription's billing cycle anchor may be,
  # and an offer it refuses would fail only when the customer continues to
  # checkout. A start within the first interval is always before the
  # subscription's first natural renewal, whenever the offer is redeemed.
  MAXIMUM_START = { "monthly" => 1.month, "annual" => 1.year }.freeze

  belongs_to :account
  belongs_to :plan

  scope :outstanding, -> { where(revoked_at: nil, redeemed_at: nil).where(expires_at: Time.current..) }

  def self.issue(account:, plan:, interval: "monthly", billing_starts_on: nil, expires_in: DEFAULT_EXPIRY)
    interval = interval.to_s
    raise Invalid, "Unknown billing interval #{interval.inspect}" unless INTERVALS.include?(interval)
    raise Invalid, "#{plan.slug} is not active" unless plan.active?
    raise Invalid, "#{plan.slug} has no #{interval} Stripe price" if plan.stripe_price_id(interval).blank?
    unless expires_in > 0 && expires_in <= MAX_EXPIRY
      raise Invalid, "The link must expire in 1 to #{MAX_EXPIRY.in_days.to_i} days"
    end

    starts_at = billing_starts_on&.in_time_zone("UTC")&.beginning_of_day
    if starts_at
      raise Invalid, "The billing start must be in the future" if starts_at <= Time.current
      if starts_at > MAXIMUM_START.fetch(interval).from_now
        raise Invalid, "The billing start can be at most one billing period (#{interval}) away"
      end
    end

    create!(account: account, plan: plan, interval: interval, billing_starts_at: starts_at,
      stripe_price_id: plan.stripe_price_id(interval),
      price_cents: interval == "annual" ? plan.annual_price_cents : plan.price_cents,
      expires_at: expires_in.from_now)
  end

  # The offer a token names, or raises Invalid when the token is forged or
  # expired, or the offer has been revoked or used, or its plan is no longer
  # sold on the terms it was issued with.
  def self.find!(token)
    payload = token.is_a?(String) && token.present? && verifier.verified(token, purpose: PURPOSE)
    offer = payload.is_a?(Hash) && find_by(id: payload["offer_id"])
    raise Invalid, "This offer is invalid or has expired." unless offer && offer.expires_at.future?

    offer.record_redemption!
    raise Invalid, "This offer is no longer available." unless offer.available?
    offer
  end

  def self.verifier
    Rails.application.message_verifier(PURPOSE)
  end

  def token
    self.class.verifier.generate({ "offer_id" => id }, purpose: PURPOSE, expires_at: expires_at)
  end

  def price_id
    stripe_price_id
  end

  # Not revoked, not used, and the plan is still active at the price the
  # offer was issued for. Expiry is checked separately by find!.
  def available?
    revoked_at.nil? && redeemed_at.nil? && plan.active? && plan.stripe_price_id(interval) == stripe_price_id
  end

  # Withdraws the offer and closes the Checkout session opened for it, if
  # one is still open, so it cannot be paid after all. The offer stays
  # revoked even when Stripe refuses to expire the session (it raises then).
  def revoke!
    update!(revoked_at: Time.current) unless revoked_at
    SubscriptionCheckout.close_for_offer(self)
  end

  # An offer is used once the workspace has started a Stripe subscription
  # after it was issued. This is read from the subscriptions Pay stores, not
  # from a click, so an abandoned checkout leaves the offer open, and a
  # subscription that is later cancelled does not reopen it.
  def record_redemption!
    return if redeemed_at
    subscription = account.first_subscription_since(created_at)
    update!(redeemed_at: subscription.created_at) if subscription
  end

  def status
    return "revoked" if revoked_at
    return "redeemed" if redeemed_at
    expires_at.future? ? "outstanding" : "expired"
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
