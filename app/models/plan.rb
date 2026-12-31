class Plan < ApplicationRecord
  # Usage limits a plan row can carry in +limits+, overriding the slug tables
  # on Account. -1 means unlimited for agent_runs and traces. retention_days
  # is how long traces are kept and must be 1 or more.
  LIMIT_KEYS = %w[agent_runs traces retention_days].freeze

  scope :active, -> { where(active: true) }
  # Listed plans appear on /plans and can be bought there. An unlisted plan is
  # sold only through a PlanOffer link issued for one workspace.
  scope :listed, -> { where(listed: true) }
  scope :paid, -> { where("price_cents > 0") }
  scope :free, -> { where(price_cents: 0) }

  validates :name, presence: true
  validates :slug, presence: true, uniqueness: true
  validate :limits_are_known_integers

  def self.for_price(price_id)
    return if price_id.blank?
    find_by(stripe_monthly_price_id: price_id) || find_by(stripe_annual_price_id: price_id)
  end

  def free?
    price_cents.zero?
  end

  def paid?
    !free?
  end

  def price_dollars
    price_cents / 100.0
  end

  def annual_price_dollars
    annual_price_cents / 100.0
  end

  # Enterprise is priced per customer, so its price is never published.
  def contact_sales?
    slug == "enterprise"
  end

  # The price fields every plan listing exposes. A contact-sales plan
  # publishes no price; price_cents stays in the database only to order the
  # plans and to mark the plan as paid.
  def pricing_props
    listed = !contact_sales?
    {
      price_cents: (price_cents if listed),
      price_dollars: (price_dollars if listed),
      annual_price_cents: (annual_price_cents if listed),
      annual_price_dollars: (annual_price_dollars if listed),
      contact_sales: contact_sales?
    }
  end

  def feature?(key)
    features&.dig(key.to_s) == true
  end

  # The plan's own value for +key+, or nil to use the slug table's.
  def limit(key)
    limits[key.to_s] if limits.is_a?(Hash)
  end

  def stripe_price_id(interval)
    interval.to_s == "annual" ? stripe_annual_price_id : stripe_monthly_price_id
  end

  private

  def limits_are_known_integers
    return errors.add(:limits, "must be a JSON object") unless limits.is_a?(Hash)
    unknown = limits.keys - LIMIT_KEYS
    errors.add(:limits, "has unknown keys: #{unknown.join(', ')}") if unknown.any?
    limits.slice(*LIMIT_KEYS).each do |key, value|
      if key == "retention_days"
        # No "unlimited" here: the retention job deletes traces older than
        # this many days, so zero or less would delete all of them.
        errors.add(:limits, "retention_days must be a whole number of days, 1 or more") unless value.is_a?(Integer) && value >= 1
      else
        errors.add(:limits, "#{key} must be a whole number, -1 for unlimited") unless value.is_a?(Integer) && value >= -1
      end
    end
  end
end
