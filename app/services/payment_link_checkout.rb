# Gives a workspace the plan somebody bought through a Stripe Payment Link.
#
# A Payment Link checkout starts on Stripe, so nothing ties its new Stripe
# customer to a workspace and Pay ignores the subscription. This finds the
# buyer's workspace by the email they paid with (creating the user and
# workspace when the email is new), records the Stripe customer on it, and
# syncs the subscription. Account#current_plan then reads the plan from the
# subscription's price or its plan_slug metadata.
#
# Only links whose metadata names a paid plan (plan_slug) are handled; other
# payment links in the same Stripe account are none of this app's business.
# In-app checkouts are tied to their workspace before they start, so they
# never reach the body of this.
class PaymentLinkCheckout
  SIGNUP_SOURCE = "payment_link"

  # +session+ is the Stripe::Checkout::Session of a checkout.session.completed
  # (or async_payment_succeeded) webhook. Returns the workspace, or nil when
  # the session is not a plan purchase through a payment link.
  def self.call(session)
    return unless session.payment_link.present? && session.mode == "subscription"
    return if session.customer.blank? || session.subscription.blank?
    return if Pay::Customer.exists?(processor: "stripe", processor_id: session.customer)

    slug = session.metadata.try(:[], :plan_slug)
    plan = Plan.active.paid.find_by(slug: slug) if slug.present?
    return unless plan

    email = session.customer_details.try(:email).presence || session.try(:customer_email)
    if email.blank?
      Rails.logger.error("Payment link checkout #{session.id} has no customer email; set the #{plan.slug} plan by hand")
      return
    end

    user, created = find_or_create_user(email, session)
    account = user.with_lock do
      user.owned_accounts.order(:id).first || create_workspace(user)
    end

    account.with_lock do
      if account.billing_subscription
        Rails.logger.warn("Workspace #{account.id} already had a subscription when payment link checkout #{session.id} completed; it now has two")
      end
      # Pay keeps processor behaviour on the STI subclass: a row made through
      # the pay_customers association is a bare Pay::Customer with no type,
      # which cannot sync a payment method or open the billing portal.
      account.pay_customers.update_all(default: false)
      Pay::Stripe::Customer.create!(owner: account, processor: "stripe", processor_id: session.customer, default: true)
    end

    Pay::Stripe::Subscription.sync(session.subscription)
    user.send_verification_email! if created

    account.reload
    unless account.current_plan&.slug == plan.slug
      Rails.logger.error("Payment link checkout #{session.id} was for #{plan.slug} but workspace #{account.id} is on " \
        "#{account.current_plan&.slug}; the link's subscription metadata needs plan_slug=#{plan.slug}")
    end
    account
  end

  # A new buyer signs in through the verification email, the same as a public
  # signup, and chooses a password while completing their profile.
  def self.find_or_create_user(email, session)
    user = User.find_by(email_address: User.new(email_address: email).email_address)
    return [ user, false ] if user

    user = User.new(email_address: email, signup_source: SIGNUP_SOURCE,
      company_name: session.customer_details.try(:business_name).presence)
    user.assign_random_password
    user.save!
    [ user, true ]
  rescue ActiveRecord::RecordNotUnique
    [ User.find_by!(email_address: User.new(email_address: email).email_address), false ]
  end
  private_class_method :find_or_create_user

  def self.create_workspace(user)
    account = Account.create!(name: "#{user.company_name.presence || user.display_name}'s Workspace", owner: user)
    account.account_memberships.create!(user: user, role: "owner")
    account
  end
  private_class_method :create_workspace
end
