class SubscriptionsController < ApplicationController
  before_action :require_authentication
  before_action :require_verified_user!
  before_action :require_account!, except: [ :checkout ]
  before_action :ensure_account_for_checkout, only: [ :checkout ]
  before_action :require_workspace_owner!, except: :index

  def index
    subscription = current_account.billing_subscription
    plan = current_account.current_plan

    render inertia: "Subscriptions/Index", props: {
      subscription: subscription ? subscription_props(subscription) : nil,
      plan: plan ? plan_props(plan) : nil,
      access_source: current_account.access_source,
      pilot_access: current_account.pilot_access_details,
      plans: Plan.active.listed.order(:price_cents).map { |p| plan_props(p) },
      stripe_public_key: stripe_public_key
    }
  end

  def checkout
    plan = Plan.active.listed.find(params[:plan_id])
    billing_interval = params[:billing_interval] || "monthly"

    price_id = case billing_interval
    when "annual"
      plan.stripe_annual_price_id
    else
      plan.stripe_monthly_price_id
    end

    unless price_id
      # The JSON branch must come first: fetch() callers parse the body, and
      # a redirect here would be swallowed silently by response.json()
      checkout_error("This plan is not available for purchase.", status: :unprocessable_entity)
      return
    end

    checkout_url = SubscriptionCheckout.call(account: current_account, plan: plan, price_id: price_id,
      success_url: subscriptions_url, cancel_url: plans_url)

    # For Inertia requests, return the URL as JSON so frontend can redirect
    if request.headers["X-Inertia"]
      render json: { checkout_url: checkout_url }
    else
      redirect_to checkout_url, allow_other_host: true
    end
  rescue SubscriptionCheckout::AlreadySubscribed
    checkout_error("This workspace already has a subscription. Manage it from Subscription.", status: :conflict)
  rescue Pay::Error, Stripe::StripeError => e
    Rails.logger.error("Stripe checkout failed for account #{current_account&.id}: #{e.class}: #{e.message}")
    checkout_error("Unable to start checkout. Please try again or contact support.", status: :service_unavailable)
  end

  def billing_portal
    pay_customer = current_account.pay_customers.where(processor: "stripe").where.not(processor_id: nil).first
    unless pay_customer
      redirect_to subscriptions_path, alert: "No billing information found."
      return
    end

    portal_session = pay_customer.billing_portal(return_url: subscriptions_url)
    redirect_to portal_session.url, allow_other_host: true
  end

  def change_plan
    plan = Plan.active.listed.paid.find(params[:plan_id])
    billing_interval = params[:billing_interval] || "monthly"
    subscription = current_account.billing_subscription

    unless subscription
      redirect_to subscriptions_path, alert: "No active subscription found."
      return
    end

    price_id = case billing_interval
    when "annual"
      plan.stripe_annual_price_id
    else
      plan.stripe_monthly_price_id
    end

    return redirect_to subscriptions_path, alert: "This plan is not available for purchase." if price_id.blank?
    # A swap prorates against the current period; while that period's invoice
    # is unpaid, it would credit time that was never paid for.
    if subscription.past_due?
      return redirect_to subscriptions_path, alert: "Your last payment is still outstanding. Update your payment method before changing plans."
    end
    subscription.swap(price_id)
    redirect_to subscriptions_path, notice: "Plan changed to #{plan.name}."
  end

  def resume
    subscription = current_account.billing_subscription

    unless subscription
      redirect_to subscriptions_path, alert: "No subscription found to resume."
      return
    end

    subscription.resume
    redirect_to subscriptions_path, notice: "Subscription resumed."
  end

  def destroy
    subscription = current_account.billing_subscription

    unless subscription
      redirect_to subscriptions_path, alert: "No active subscription found."
      return
    end

    subscription.cancel
    redirect_to subscriptions_path, notice: "Subscription cancelled. Access continues until the end of the billing period."
  end

  private

  def current_user
    Current.session&.user
  end

  def current_account
    @current_account ||= Current.account
  end

  def require_workspace_owner!
    head :forbidden unless current_account&.owner_id == current_user.id
  end

  def require_account!
    unless current_account
      redirect_to dashboard_path, alert: "Please set up an account first."
    end
  end

  def ensure_account_for_checkout
    return if current_account
    current_user.with_lock do
      @current_account = current_user.primary_account || current_user.owned_accounts.create!(
        name: "#{current_user.email_address.split('@').first}'s Account")
      @current_account.account_memberships.find_or_create_by!(user: current_user) { |membership| membership.role = "owner" }
      Current.session.update!(account: @current_account)
    end
  end

  # Renders checkout failures in a shape each caller can consume: JSON for
  # fetch()/Inertia callers, flash redirect for plain form posts.
  def checkout_error(message, status:)
    if request.headers["X-Inertia"]
      render json: { error: message }, status: status
    else
      redirect_to plans_path, alert: message
    end
  end

  def stripe_public_key
    Rails.application.credentials.dig(:stripe, :public_key) || ENV["STRIPE_PUBLIC_KEY"]
  end

  def subscription_props(subscription)
    {
      id: subscription.id,
      processor_plan: subscription.processor_plan,
      status: subscription.status,
      trial_ends_at: subscription.trial_ends_at&.iso8601,
      ends_at: subscription.ends_at&.iso8601,
      created_at: subscription.created_at.iso8601,
      on_trial: subscription.on_trial?,
      cancelled: subscription.ends_at.present?,
      active: subscription.active?
    }
  end

  def plan_props(plan)
    {
      id: plan.id,
      name: plan.name,
      slug: plan.slug,
      **plan.pricing_props,
      trial_days: plan.trial_days,
      included_seats: plan.included_seats,
      included_workspaces: plan.included_workspaces,
      features: plan.features,
      free: plan.free?
    }
  end
end
