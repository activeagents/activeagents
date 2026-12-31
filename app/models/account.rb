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
  has_many :plan_offers, dependent: :delete_all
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
  # A past_due subscription still counts for PAST_DUE_GRACE: Stripe is
  # retrying the payment, and dropping to Free on the first failed renewal
  # would cut seats and shorten retention for a customer whose card merely
  # expired.
  #
  # With more than one, a subscription in good standing wins over a past_due
  # one, and the newest wins among equals, so the plan, the retention window
  # and what Cancel acts on do not depend on the order rows come back in.
  def billing_subscription
    subscriptions = stripe_subscriptions.sort_by(&:created_at).reverse
    subscriptions.find(&:active?) || subscriptions.find { |subscription| entitled?(subscription) }
  end

  def complimentary_subscription
    pay_customers.where(processor: "fake_processor").flat_map(&:subscriptions).find(&:active?)
  end

  def subscribed?
    billing_subscription.present?
  end

  # The first Stripe subscription created for this workspace since +time+,
  # whatever its status now, or nil. A PlanOffer uses this to tell that it
  # has been taken up.
  def first_subscription_since(time)
    stripe_subscriptions.select { |subscription| subscription.created_at >= time }.min_by(&:created_at)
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
      return plan_for_subscription(subscription) || unknown_price_plan(subscription)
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

  # How long this workspace's traces are kept. A workspace that just lost
  # paid or pilot access keeps the longer window for RETENTION_GRACE, so a
  # cancellation (or a lapsed card) never triggers an immediate purge. A
  # subscription whose plan cannot be told (see unknown_price_plan) gets
  # Free's limits but keeps Pro's window: limits can be put right afterwards,
  # deleted traces cannot.
  def trace_retention
    windows = [ retention_for(current_plan) ]
    windows << retention_for(Plan.find_by(slug: "pro")) if pro_access_grant&.retention_grace?
    if (subscription = billing_subscription) && plan_for_subscription(subscription).nil?
      windows << retention_for(Plan.find_by(slug: "pro"))
    end
    recently_lapsed_subscriptions.each { |lapsed| windows << retention_for(plan_for_subscription(lapsed)) }
    windows.max
  end

  RETENTION_GRACE = 14.days

  # How long a past_due subscription keeps its plan, counted from the start
  # of the unpaid period. Stripe's retry schedule and what it does once
  # retries run out are settings of the Stripe account, which this app cannot
  # read, so the entitlement is capped here as well: a subscription Stripe
  # leaves past_due indefinitely stops conferring the plan after this long.
  PAST_DUE_GRACE = 30.days

  # Thrown away by the error reporter's throttle below; never raised.
  class UnknownPrice < StandardError; end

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

  def effective_agent_runs_limit
    plan_limit(current_plan, "agent_runs", USAGE_LIMITS)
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

  def effective_trace_limit
    plan_limit(current_plan, "traces", TRACE_LIMITS)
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

  private

  def stripe_subscriptions
    pay_customers.where.not(processor: "fake_processor").flat_map(&:subscriptions)
  end

  def entitled?(subscription)
    return true if subscription.active?
    # Stripe opens the new billing period before it attempts the charge, so
    # the period's start is when the unpaid invoice fell due. A row Pay has
    # not given a period falls back to its last sync.
    subscription.past_due? &&
      (subscription.current_period_start || subscription.updated_at) > PAST_DUE_GRACE.ago
  end

  # The plan a Stripe subscription pays for: the plan row that lists its
  # price (Pay's processor_plan, the first item's price), else the plan its
  # metadata names (founder pricing and payment links, see negotiated_plan).
  # nil when neither tells.
  def plan_for_subscription(subscription)
    Plan.for_price(subscription.processor_plan) || negotiated_plan(subscription)
  end

  # A subscription whose plan cannot be told is a configuration error or a
  # subscription to something else in the same Stripe account. It gets Free,
  # as it always has, so that an unrelated subscription never confers paid
  # limits, and it is reported so that a customer paying for a plan whose
  # price was never recorded is noticed. trace_retention keeps their traces
  # meanwhile.
  def unknown_price_plan(subscription)
    report_unknown_price(subscription)
    Plan.free.first
  end

  def report_unknown_price(subscription)
    # current_plan is read on every ingest request; report once an hour.
    key = "account:#{id}:unknown_price:#{subscription.processor_plan}"
    return unless Rails.cache.write(key, true, unless_exist: true, expires_in: 1.hour)
    Rails.error.report(UnknownPrice.new("Subscription #{subscription.processor_id} pays for price " \
      "#{subscription.processor_plan.inspect}, which no plan lists and whose metadata names no plan; " \
      "treating the workspace as Free"),
      handled: true, context: { account_id: id })
  end

  # Statuses of a checkout that never became a subscription: it conferred
  # nothing, so it leaves no retention to keep.
  NEVER_ENTITLED = %w[incomplete incomplete_expired].freeze

  # The Stripe subscriptions that stopped conferring access within
  # RETENTION_GRACE. The longest of their windows is kept, so a later failed
  # attempt at a smaller plan does not shorten the grace of the plan that
  # just ended.
  def recently_lapsed_subscriptions
    since = RETENTION_GRACE.ago
    stripe_subscriptions
      .reject { |subscription| entitled?(subscription) || NEVER_ENTITLED.include?(subscription.status) }
      .select { |subscription| (subscription.ends_at || subscription.updated_at) >= since }
  end

  # The plan row's own limit for +key+ when it sets one, else the slug
  # table's, else Free's.
  def plan_limit(plan, key, table)
    plan&.limit(key) || table.fetch(plan&.slug.to_s) { table.fetch("free") }
  end

  def retention_for(plan)
    days = plan&.limit("retention_days")
    # Plan validates this as 1 or more; a row that slipped past must not
    # become a zero or negative window, which would delete everything.
    return days.days if days&.positive?
    TRACE_RETENTION.fetch(plan&.slug.to_s) { TRACE_RETENTION.fetch("free") }
  end
end
