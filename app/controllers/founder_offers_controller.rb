# The private Founders Edition link: /founders/:token. A visitor signs up or
# signs in, comes back here, and continues to Stripe Checkout at the founder
# price. See FounderOffer for the link and FounderCheckout for the checkout.
class FounderOffersController < ApplicationController
  allow_unauthenticated_access only: :show
  layout "pilot"
  before_action :private_response
  before_action :require_valid_token
  before_action :resume_session, only: :show
  before_action :require_verified_user!, only: :checkout
  rate_limit to: 10, within: 3.minutes, only: :checkout

  def show
    # Signing up or in from here returns to this page.
    session[:founder_offer_token] = params[:token]
    session[:return_to_after_authenticating] = founder_offer_url(params[:token]) unless Current.user
    @account = Current.account if Current.user&.email_verified?
    @owner = @account && @account.owner_id == Current.user.id
  end

  def checkout
    account = Current.account
    unless account && account.owner_id == Current.user.id
      return redirect_to founder_offer_path(params[:token]), alert: "Only the workspace owner can subscribe."
    end

    url = FounderCheckout.call(account: account, success_url: subscriptions_url,
      cancel_url: founder_offer_url(params[:token]))
    session.delete(:founder_offer_token)
    redirect_to url, allow_other_host: true
  rescue SubscriptionCheckout::AlreadySubscribed
    redirect_to subscriptions_path, alert: "This workspace already has a subscription. Manage it from Subscription."
  rescue SubscriptionCheckout::SessionPending
    redirect_to founder_offer_path(params[:token]), alert: "A checkout started earlier is still open for this workspace. Please try again tomorrow, or contact support."
  rescue FounderCheckout::Unavailable, Pay::Error, Stripe::StripeError => e
    Rails.logger.error("Founder checkout failed for account #{account&.id}: #{e.class}: #{e.message}")
    redirect_to founder_offer_path(params[:token]), alert: "Unable to start checkout. Please try again or contact support."
  end

  private

  def require_valid_token
    head :not_found unless FounderOffer.valid_token?(params[:token]) && FounderOffer.plan
  end

  # Keep the token out of caches and out of the Referer sent to other sites.
  def private_response
    response.headers["Cache-Control"] = "no-store"
    response.headers["Referrer-Policy"] = "strict-origin"
  end
end
