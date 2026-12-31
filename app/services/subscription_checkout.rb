# Serialize checkout creation per workspace and reuse its still-open session.
# Entitlements are supplied only by Pay's subscription lifecycle, never this URL.
#
# A workspace has at most one open session, and accounts.checkout_key records
# what it was opened for: a public plan price, one PlanOffer with its billing
# start, or the founder price. A session is reused only for the same thing,
# so what the customer was shown is what the session charges; any other open
# session is expired in Stripe before a new one opens, because two open
# sessions could both be paid.
class SubscriptionCheckout
  class AlreadySubscribed < StandardError; end
  # An open session this app cannot expire (it was opened before session ids
  # were recorded) stands in the way. It lapses by itself within a day.
  class SessionPending < StandardError; end

  # The public checkout for a listed plan, with the plan's trial.
  def self.call(account:, plan:, price_id:, success_url:, cancel_url:)
    data = plan.trial_days.positive? ? { trial_period_days: plan.trial_days } : {}
    session_url(account: account, key: "plan:#{price_id}", price_id: price_id, subscription_data: data,
      success_url: success_url, cancel_url: cancel_url) { [ { price: price_id, quantity: 1 } ] }
  end

  # The checkout for a PlanOffer. Its terms are the offer's: no trial, and
  # when the offer has a billing start, the subscription is anchored there
  # with no proration, so the workspace subscribes now and is first charged
  # on that date.
  def self.for_offer(offer:, success_url:, cancel_url:)
    anchor = offer.billing_cycle_anchor
    data = anchor ? { billing_cycle_anchor: anchor.to_i, proration_behavior: "none" } : {}
    session_url(account: offer.account, key: "offer:#{offer.id}:#{anchor&.to_i || 'now'}", price_id: offer.price_id,
      subscription_data: data, success_url: success_url, cancel_url: cancel_url) { [ { price: offer.price_id, quantity: 1 } ] }
  end

  # Returns the URL of the workspace's Checkout session for +key+, opening
  # one with the line items the block returns unless one is already open.
  def self.session_url(account:, key:, success_url:, cancel_url:, price_id: nil, subscription_data: {})
    account.with_lock do
      raise AlreadySubscribed if account.billing_subscription
      if account.checkout_url? && account.checkout_expires_at&.future?
        return account.checkout_url if reusable?(account, key)
        # Stripe refuses to expire a session that was just completed, and
        # that error stops this checkout too.
        raise SessionPending unless account.checkout_session_id
        expire_session(account.checkout_session_id)
      end

      customer = account.set_payment_processor(:stripe)
      checkout = customer.checkout(mode: "subscription", line_items: yield,
        success_url: success_url, cancel_url: cancel_url, subscription_data: subscription_data)
      account.update!(checkout_url: checkout.url, checkout_expires_at: Time.at(checkout.expires_at),
        checkout_key: key, checkout_price_id: price_id, checkout_session_id: checkout.id)
      checkout.url
    end
  end

  # The open session was opened for exactly this. One opened before keys
  # were recorded was a public plan checkout, and the public checkout goes on
  # reusing it as it did then; an offer or the founder price never does.
  def self.reusable?(account, key)
    return account.checkout_key == key if account.checkout_key
    account.checkout_session_id.nil? && key.start_with?("plan:")
  end
  private_class_method :reusable?

  # Expires the workspace's open session if it was opened for +offer+.
  def self.close_for_offer(offer)
    account = offer.account
    account.with_lock do
      next unless account.checkout_key.to_s.start_with?("offer:#{offer.id}:")
      expire_session(account.checkout_session_id) if account.checkout_session_id && account.checkout_expires_at&.future?
      account.update!(checkout_url: nil, checkout_expires_at: nil, checkout_key: nil, checkout_price_id: nil,
        checkout_session_id: nil)
    end
  end

  def self.expire_session(session_id)
    Stripe::Checkout::Session.expire(session_id)
  end
end
