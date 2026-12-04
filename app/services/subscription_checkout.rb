# Serialize checkout creation per workspace and reuse its still-open session.
# Entitlements are supplied only by Pay's subscription lifecycle, never this URL.
class SubscriptionCheckout
  class AlreadySubscribed < StandardError; end

  # +billing_cycle_anchor+ (a future Time) starts billing on that date with no
  # proration: the workspace subscribes now and is first charged then.
  def self.call(account:, plan:, price_id:, success_url:, cancel_url:, billing_cycle_anchor: nil)
    account.with_lock do
      raise AlreadySubscribed if account.billing_subscription
      if account.checkout_url? && account.checkout_expires_at&.future?
        # Reuse an open session for the same price. One opened before prices
        # were recorded is reused as before; it lapses within a day.
        return account.checkout_url if account.checkout_price_id.nil? || account.checkout_price_id == price_id
        # A session for another price (a public plan, then a private offer) is
        # expired first: two open sessions could both be paid, leaving the
        # workspace with two subscriptions. Stripe refuses to expire one that
        # was just completed, and that error stops this checkout too.
        expire_session(account.checkout_session_id) if account.checkout_session_id
      end

      customer = account.set_payment_processor(:stripe)
      checkout = customer.checkout(mode: "subscription",
        line_items: [ { price: price_id, quantity: 1 } ], success_url: success_url, cancel_url: cancel_url,
        subscription_data: subscription_data(plan, billing_cycle_anchor))
      account.update!(checkout_url: checkout.url, checkout_expires_at: Time.at(checkout.expires_at),
        checkout_price_id: price_id, checkout_session_id: checkout.id)
      checkout.url
    end
  end

  def self.expire_session(session_id)
    Stripe::Checkout::Session.expire(session_id)
  end

  def self.subscription_data(plan, billing_cycle_anchor)
    data = plan.trial_days.positive? ? { trial_period_days: plan.trial_days } : {}
    if billing_cycle_anchor
      data.merge!(billing_cycle_anchor: billing_cycle_anchor.to_i, proration_behavior: "none")
    end
    data
  end
  private_class_method :subscription_data
end
