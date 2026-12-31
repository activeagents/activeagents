# The page a PlanOffer link opens: the workspace's owner reviews the offer and
# continues to Stripe Checkout for that plan. Signing in is required, and the
# token alone grants nothing: only the named workspace's owner can redeem it,
# and a revoked, used or expired offer shows the unavailable page.
class PlanOffersController < ApplicationController
  layout "pilot"
  before_action :private_response
  before_action :require_verified_user!
  before_action :load_offer
  rate_limit to: 10, within: 3.minutes, only: :create

  def show
  end

  def create
    unless @offer.redeemable_by?(Current.user)
      render :show, status: :forbidden
      return
    end

    # Land the success page on the offered workspace, whichever was selected.
    Current.session.update!(account: @offer.account)
    checkout_url = SubscriptionCheckout.for_offer(offer: @offer,
      success_url: subscriptions_url, cancel_url: plan_offer_url(token: @offer.token))
    redirect_to checkout_url, allow_other_host: true
  rescue SubscriptionCheckout::AlreadySubscribed
    redirect_to subscriptions_path, alert: "This workspace already has a subscription. Contact us to change it."
  rescue SubscriptionCheckout::SessionPending
    flash.now[:alert] = "A checkout started earlier is still open for this workspace. Please try again tomorrow, or contact us."
    render :show, status: :conflict
  rescue Pay::Error, Stripe::StripeError => error
    Rails.logger.error("Offer checkout failed for account #{@offer.account.id}: #{error.class}: #{error.message}")
    flash.now[:alert] = "Unable to start checkout. Please try again or contact support."
    render :show, status: :service_unavailable
  end

  private

  def private_response
    response.headers["Cache-Control"] = "no-store"
    # Keep the token out of any Referer sent to Stripe or elsewhere.
    response.headers["Referrer-Policy"] = "strict-origin"
  end

  def load_offer
    @offer = PlanOffer.find!(params[:token])
  rescue PlanOffer::Invalid
    render :unavailable, status: :gone
  end
end
