class Plan < ApplicationRecord
  scope :active, -> { where(active: true) }
  scope :paid, -> { where("price_cents > 0") }
  scope :free, -> { where(price_cents: 0) }

  validates :name, presence: true
  validates :slug, presence: true, uniqueness: true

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
end
