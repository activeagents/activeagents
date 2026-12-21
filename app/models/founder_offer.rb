# The Founders Edition of Enterprise: the Enterprise plan at a fixed founder
# price, offered through a private link (/founders/:token) rather than the
# pricing page. Whoever holds the link can sign up and subscribe; the link is
# reusable. To retire every link handed out so far, bump VERSION.
class FounderOffer
  VERSION = 1
  PLAN_SLUG = "enterprise"
  PRICE_CENTS = 50_000
  # The price in Stripe. Production has it; see FounderCheckout for test mode.
  LOOKUP_KEY = "activeagents_enterprise_founder_monthly_usd_50000_v1"

  # Derived from the app's secret, so it differs per environment and needs no
  # configuration. Admins read the link off the pilot admin page.
  def self.token
    key = Rails.application.key_generator.generate_key("founder offer v#{VERSION}", 32)
    OpenSSL::HMAC.hexdigest("SHA256", key, PLAN_SLUG).first(32)
  end

  def self.valid_token?(token)
    token.is_a?(String) && ActiveSupport::SecurityUtils.secure_compare(token, self.token)
  end

  def self.plan
    Plan.active.find_by(slug: PLAN_SLUG)
  end

  def self.price_dollars
    PRICE_CENTS / 100
  end
end
