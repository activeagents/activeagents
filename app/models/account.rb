class Account < ApplicationRecord
  pay_customer stripe_attributes: :stripe_attributes

  belongs_to :owner, class_name: "User", inverse_of: :owned_accounts
  delegate :email_address, to: :owner
  alias_method :email, :email_address
  has_many :account_memberships, dependent: :destroy
  has_many :members, through: :account_memberships, source: :user
  has_many :telemetry_traces, dependent: :delete_all
  # Lives in the dashboard engine now, so the association names it explicitly:
  # Rails resolves a bare :agents to a class literally named Agent, and the
  # app-level constant is an alias rather than a class of its own.
  has_many :api_keys, class_name: "ActionAgent::ApiKey", dependent: :destroy
  has_many :provider_keys, class_name: "ActionAgent::ProviderKey", dependent: :destroy
  has_one :github_connection, class_name: "ActionAgent::GithubConnection", dependent: :destroy
  has_one :pro_access_grant, dependent: :destroy
  # A pilot invitation records how the workspace came to have Pro, so it
  # blocks deleting the workspace. Teammate invitations go with it.
  has_many :pilot_invitations, -> { pilot }, class_name: "WorkspaceInvitation", dependent: :restrict_with_error
  has_many :teammate_invitations, -> { teammate }, class_name: "WorkspaceInvitation", dependent: :delete_all

  # Legacy bearer token used by the activeagent gem's telemetry reporter to
  # push traces to POST /v1/traces. New keys are generated per-account as
  # ApiKey records (Settings -> API Keys); both authenticate ingest.
  has_secure_token :telemetry_api_key, length: 36

  validates :name, presence: true

  # Returns the account a Bearer token authenticates, or nil: the account of an
  # ApiKey (Settings -> API Keys), which records the key's use, else the
  # account whose telemetry_api_key the token is.
  def self.authenticate_api_token(token)
    return if token.blank?

    if (api_key = ActionAgent::ApiKey.authenticate(token))
      api_key.touch_last_used!
      return api_key.account
    end

    find_by(telemetry_api_key: token)
  end

  # Agent execution limits per monthly period, by plan slug.
  # Free is a deliberately low observability trial — enough to evaluate the
  # product, not enough to run production on. Pro matches the advertised
  # 10,000 executions/month on the pricing page.
  USAGE_LIMITS = {
    "free" => 25,
    "pro" => 10_000,
    "enterprise" => -1 # Unlimited
  }.freeze

  # Telemetry trace ingestion limits by plan (traces per monthly period).
  # Free is trial-sized (see USAGE_LIMITS note).
  TRACE_LIMITS = {
    "free" => 250,
    "pro" => 25_000,
    "enterprise" => -1 # Unlimited
  }.freeze

  def stripe_attributes(pay_customer)
    {
      metadata: {
        account_id: id,
        account_name: name
      }
    }
  end

  def active_subscription
    billing_subscription || complimentary_subscription
  end

  # fake_processor and app-managed grants confer access, never paid status.
  def billing_subscription
    pay_customers.where.not(processor: "fake_processor").flat_map(&:subscriptions).find(&:active?)
  end

  def complimentary_subscription
    pay_customers.where(processor: "fake_processor").flat_map(&:subscriptions).find(&:active?)
  end

  def subscribed?
    billing_subscription.present?
  end

  def paid_subscriber?
    subscription = billing_subscription
    subscription.present? && subscription.status == "active" && !subscription.on_trial?
  end

  def access_source
    return billing_subscription.on_trial? ? "trial" : "subscription" if billing_subscription
    return "complimentary_pilot" if pro_access_grant&.active?
    return "legacy_complimentary" if complimentary_subscription
    "free"
  end

  def current_plan
    if (subscription = billing_subscription)
      price_id = subscription.processor_plan
      return Plan.find_by(stripe_monthly_price_id: price_id) || Plan.find_by(stripe_annual_price_id: price_id) ||
          negotiated_plan(subscription) || Plan.free.first
    end
    return Plan.find_by!(slug: "pro") if pro_access_grant&.active?
    return Plan.find_by(slug: complimentary_subscription.processor_plan) || Plan.free.first if complimentary_subscription
    Plan.free.first
  end

  # A subscription at a price no plan lists (founder pricing sold through a
  # Stripe Payment Link) names its plan in the subscription's metadata, which
  # only the Stripe account can set. See PaymentLinkCheckout.
  def negotiated_plan(subscription)
    slug = (subscription.metadata || {})["plan_slug"]
    Plan.find_by(slug: slug) if slug.present?
  end

  def trace_retention
    retention = TRACE_RETENTION.fetch(current_plan&.slug || "free")
    pro_access_grant&.retention_grace? ? [ retention, TRACE_RETENTION.fetch("pro") ].max : retention
  end

  def pilot_access_details
    grant = pro_access_grant
    return unless grant
    { active: grant.active?, review_on: grant.review_on, expires_at: grant.expires_at,
      revoked_at: grant.revoked_at, source: grant.source }
  end

  # Usage tracking methods
  def reset_usage_period_if_needed!
    period_start = usage_period_start || created_at
    if period_start < 1.month.ago
      update!(
        agent_runs_this_period: 0,
        usage_period_start: Time.current.beginning_of_month
      )
    end
  end

  # How long each plan's traces are kept, backing the retention promises on
  # the pricing page. Read by the engine's TraceRetentionJob through
  # ActionAgent.trace_retention.
  TRACE_RETENTION = {
    "free" => 3.days,
    "pro" => 14.days,
    "enterprise" => 400.days
  }.freeze

  def increment_agent_runs!
    reset_usage_period_if_needed!
    increment!(:agent_runs_this_period)
  end

  def agent_runs_remaining
    limit = effective_agent_runs_limit
    return Float::INFINITY if limit == -1
    [ limit - agent_runs_this_period, 0 ].max
  end

  def can_run_agent?
    reset_usage_period_if_needed!
    limit = effective_agent_runs_limit
    return true if limit == -1  # Unlimited
    agent_runs_this_period < limit
  end

  # The plan's cap, unless an administrator set a run allowance on the
  # workspace's active Pro grant. The allowance only ever raises the limit:
  # the result is the larger of what the plan (a subscription included) and
  # the grant allow, so subscribing never lowers it.
  def effective_agent_runs_limit(plan: current_plan)
    plan_limit = USAGE_LIMITS[plan&.slug || "free"] || USAGE_LIMITS["free"]
    allowance = pilot_agent_runs_allowance
    return plan_limit if allowance.nil? || plan_limit == -1
    return -1 if allowance == ProAccessGrant::UNLIMITED_RUNS

    [ plan_limit, allowance ].max
  end

  # The run allowance the workspace's grant confers right now: nil when there
  # is no active grant, when the grant sets none (the default), or when it is
  # unlimited but withheld. It stops applying the moment the grant ends.
  def pilot_agent_runs_allowance
    grant = pro_access_grant
    return unless grant&.active?
    return if pilot_unlimited_runs_withheld?

    grant.agent_runs_limit
  end

  # An unlimited allowance is not honoured for a workspace with no provider
  # key of its own: its runs would be billed to the platform's keys with
  # nothing bounding them, so the plan's cap applies instead.
  def pilot_unlimited_runs_withheld?
    grant = pro_access_grant
    return false unless grant&.active?

    grant.agent_runs_limit == ProAccessGrant::UNLIMITED_RUNS && provider_keys.none?
  end

  def usage_stats
    {
      runs_used: agent_runs_this_period,
      runs_limit: effective_agent_runs_limit,
      runs_remaining: agent_runs_remaining,
      can_run: can_run_agent?,
      period_start: usage_period_start&.iso8601,
      plan: current_plan&.slug || "free",
      traces_used: telemetry_traces_this_period,
      traces_limit: effective_trace_limit,
      tokens_used: telemetry_tokens_this_period
    }
  end

  # -- Telemetry trace quota -------------------------------------------------

  def effective_trace_limit(plan: current_plan)
    TRACE_LIMITS[plan&.slug || "free"] || TRACE_LIMITS["free"]
  end

  def telemetry_traces_this_period
    telemetry_traces.where(timestamp: (usage_period_start || created_at)..).count
  end

  def telemetry_tokens_this_period
    telemetry_traces.where(timestamp: (usage_period_start || created_at)..)
      .sum("total_input_tokens + total_output_tokens + total_thinking_tokens")
  end

  def can_ingest_traces?
    limit = effective_trace_limit
    return true if limit == -1
    telemetry_traces_this_period < limit
  end

  # Called by ActionAgent::Api::TracesController on every
  # authenticated ingest request (rate-limit hook).
  def increment_telemetry_usage!
    reset_usage_period_if_needed!
  end

  # The account's stored credential record for an LLM provider, or nil when
  # the user hasn't configured one. Generation runs prefer this over the
  # platform's ENV keys.
  def provider_key_for(provider)
    provider_keys.find_by(provider: provider.to_s)
  end

  # -- Seats -----------------------------------------------------------------

  # The seats the current plan includes, or -1 for unlimited.
  def seat_limit
    current_plan&.included_seats || 1
  end

  # Members plus the teammate invitations still holding a seat, leaving out
  # +except+ (an invitation about to be resent).
  def seats_in_use(except: nil)
    invitations = teammate_invitations.holding_seat
    invitations = invitations.where.not(id: except.id) if except
    account_memberships.count + invitations.count
  end

  def seat_available?(except: nil)
    seat_limit.negative? || seats_in_use(except: except) < seat_limit
  end
end
