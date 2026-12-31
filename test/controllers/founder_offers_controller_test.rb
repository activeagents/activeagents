require "test_helper"
require_relative "../support/pilot_helpers"

class FounderOffersControllerTest < ActionDispatch::IntegrationTest
  include PilotHelpers

  setup do
    create_pilot_plans
    @plan = Plan.create!(name: "ActiveAgent Enterprise", slug: "enterprise", price_cents: 26_900, included_seats: -1)
    @token = FounderOffer.token
  end

  test "a wrong token, or no active Enterprise plan, is not found" do
    get "/founders/nope"
    assert_response :not_found

    @plan.update!(active: false)
    get "/founders/#{@token}"
    assert_response :not_found
  end

  test "a visitor sees the offer and returns to it after signing in" do
    get "/founders/#{@token}"
    assert_response :success
    assert_includes response.body, "$500 per month"
    assert_includes response.body, "Create an account"
    assert_equal "no-store", response.headers["Cache-Control"]

    create_account(owner: create_user(email: "founder@example.com"))
    post "/session", params: { email_address: "founder@example.com", password: "password123" }
    assert_redirected_to "/founders/#{@token}"

    follow_redirect!
    assert_includes response.body, "Continue to secure checkout"
  end

  test "a signup from the link skips the plan picker and goes from profile straight to founder checkout" do
    get "/founders/#{@token}"
    post "/registration", params: { user: { email_address: "new@example.com", password: "password123",
      password_confirmation: "password123" } }
    user = User.find_by!(email_address: "new@example.com")
    assert_equal "founder_offer", user.signup_source
    user.primary_account.pay_customers.create!(processor: "stripe", processor_id: "cus_new", default: true)

    get "/verify_email", params: { token: user.email_verification_token }
    follow_redirect!
    assert_includes response.body, "Founders Edition"
    assert_includes response.body, "$500"
    assert_includes response.body, "Continue to checkout"
    assert_not_includes response.body, "Choose your plan"

    arguments = complete_profile_with_checkout
    assert_redirected_to "https://checkout.stripe.test/c/founder"
    assert_equal({ plan_slug: "enterprise", pricing: "founder" }, arguments[:subscription_data][:metadata])
    assert arguments[:cancel_url].start_with?("http://www.example.com/founders/#{@token}")
  end

  test "the offer survives verifying in a browser that never saw the link" do
    user = create_user(email: "new@example.com", signup_source: "founder_offer")
    create_account(owner: user).pay_customers.create!(processor: "stripe", processor_id: "cus_new", default: true)
    sign_in_as(user)

    get "/complete_profile"
    assert_includes response.body, "Founders Edition"
    complete_profile_with_checkout
    assert_redirected_to "https://checkout.stripe.test/c/founder"
  end

  test "an ordinary signup still sees the plan picker, and a founder who already subscribes gets no second checkout" do
    user = create_user(email: "plain@example.com")
    create_account(owner: user)
    sign_in_as(user)
    get "/complete_profile"
    assert_includes response.body, "Choose your plan"
    delete "/session"

    founder = create_user(email: "paid@example.com", signup_source: "founder_offer")
    create_paid_subscription(create_account(owner: founder))
    sign_in_as(founder)
    get "/complete_profile"
    assert_includes response.body, "Choose your plan"
  end

  test "when checkout cannot start after the profile, the founder lands on the offer page to retry" do
    user = create_user(email: "new@example.com", signup_source: "founder_offer")
    create_account(owner: user)
    sign_in_as(user)

    # Stripe is not configured in test, so the price lookup raises.
    patch "/complete_profile", params: { user: profile_params }
    assert_redirected_to "http://www.example.com/founders/#{@token}"
    assert_includes flash[:alert], "couldn't start checkout"
  end

  test "the pending-verification page can ask whether the email is verified yet" do
    user = create_user(email: "new@example.com", email_verified: false)
    create_account(owner: user)
    sign_in_as(user)

    get "/verification_status"
    assert_equal({ "verified" => false, "redirect_to" => nil }, response.parsed_body)

    user.update!(email_verified: true)
    get "/verification_status"
    assert_equal({ "verified" => true, "redirect_to" => "/complete_profile" }, response.parsed_body)
  end

  test "checkout sends the workspace owner to Stripe at the founder price with the plan in metadata" do
    account = create_account(owner: create_user(email: "founder@example.com"))
    account.pay_customers.create!(processor: "stripe", processor_id: "cus_founder", default: true)
    sign_in_as(account.owner)

    arguments = nil
    checkout = lambda do |params, *|
      arguments = params
      Stripe::Checkout::Session.construct_from(id: "cs_1", url: "https://checkout.stripe.test/c/founder",
        expires_at: 1.day.from_now.to_i)
    end
    with_price("price_founder") do
      with_method(Stripe::Checkout::Session, :create, checkout) do
        post "/founders/#{@token}/checkout"
      end
    end

    assert_redirected_to "https://checkout.stripe.test/c/founder"
    assert_equal "subscription", arguments[:mode]
    assert_equal [ { price: "price_founder", quantity: 1 } ], arguments[:line_items]
    assert_equal({ plan_slug: "enterprise", pricing: "founder" }, arguments[:subscription_data][:metadata])
    assert_equal "cus_founder", arguments[:customer]
    assert_equal "free", account.reload.current_plan.slug, "starting checkout grants nothing"
    assert_equal [ "founder:v#{FounderOffer::VERSION}", "cs_1" ], account.values_at(:checkout_key, :checkout_session_id)

    # A second click reuses the open session: Stripe is not asked again.
    post "/founders/#{@token}/checkout"
    assert_redirected_to "https://checkout.stripe.test/c/founder"
  end

  test "a test-mode Stripe account without the founder price gets an inline one; live mode refuses" do
    with_price(nil) do
      with_method(Stripe, :api_key, -> { "sk_test_123" }) do
        item = FounderCheckout.line_item
        assert_equal 50_000, item[:price_data][:unit_amount]
        assert_equal({ interval: "month" }, item[:price_data][:recurring])
      end
      with_method(Stripe, :api_key, -> { "sk_live_123" }) do
        assert_raises(FounderCheckout::Unavailable) { FounderCheckout.line_item }
      end
    end
  end

  test "a workspace that already subscribes is sent to its subscription" do
    account = create_account(owner: create_user(email: "founder@example.com"))
    create_paid_subscription(account)
    sign_in_as(account.owner)

    get "/founders/#{@token}"
    assert_includes response.body, "already has a subscription"

    post "/founders/#{@token}/checkout"
    assert_redirected_to "/subscriptions"
  end

  test "a member who does not own the workspace cannot subscribe it" do
    account = create_account(owner: create_user)
    member = create_user(email: "member@example.com")
    account.account_memberships.create!(user: member, role: "member")
    sign_in_as(member)

    get "/founders/#{@token}"
    assert_includes response.body, "Only a workspace's owner can subscribe"
    post "/founders/#{@token}/checkout"
    assert_redirected_to "/founders/#{@token}"
  end

  test "checkout needs a signed-in, verified user and survives a Stripe failure" do
    post "/founders/#{@token}/checkout"
    assert_redirected_to "/session/new"

    account = create_account(owner: create_user(email: "founder@example.com"))
    sign_in_as(account.owner)
    # Stripe is not configured in test, so the price lookup raises.
    post "/founders/#{@token}/checkout"
    assert_redirected_to "/founders/#{@token}"
    assert_includes flash[:alert], "Unable to start checkout"
  end

  test "the pilot admin page shows the link to admins" do
    admin = create_user(email: "admin@example.com", admin: true)
    create_account(owner: admin)
    sign_in_as(admin)

    get "/admin/pilots"
    assert_includes response.body, "/founders/#{@token}"
  end

  private

  def profile_params
    { first_name: "Fay", last_name: "Founder", password: "password123", password_confirmation: "password123" }
  end

  # Completes the profile with Stripe faked; returns what Checkout was asked for.
  def complete_profile_with_checkout
    arguments = nil
    checkout = lambda do |params, *|
      arguments = params
      Stripe::Checkout::Session.construct_from(id: "cs_1", url: "https://checkout.stripe.test/c/founder",
        expires_at: 1.day.from_now.to_i)
    end
    with_price("price_founder") do
      with_method(Stripe::Checkout::Session, :create, checkout) do
        patch "/complete_profile", params: { user: profile_params }
      end
    end
    arguments
  end

  def with_price(id, &block)
    prices = id ? [ { id: id } ] : []
    list = Stripe::ListObject.construct_from(object: "list", data: prices, has_more: false)
    with_method(Stripe::Price, :list, ->(*) { list }, &block)
  end
end
