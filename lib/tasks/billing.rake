# frozen_string_literal: true

namespace :billing do
  desc "Create an unlisted plan sold only through offer links, or change the attributes passed on an existing one " \
       "(SLUG= [NAME=] [PRICE_CENTS=] [ANNUAL_PRICE_CENTS=] [SEATS=] [LIMITS='{\"traces\":-1}'] [FEATURES_FROM=slug] [REACTIVATE=1])"
  task create_plan: :environment do
    slug = ENV.fetch("SLUG") { abort "SLUG is required" }
    plan = Plan.find_or_initialize_by(slug: slug)
    abort "#{slug} is a listed plan; edit it in db/seeds.rb" if plan.persisted? && plan.listed?

    # Only what is passed changes. A rerun to fix one attribute must not put
    # the others back to defaults: subscribers' limits are read from this row.
    changes = {}
    changes[:name] = ENV["NAME"] if ENV["NAME"].present?
    changes[:price_cents] = Integer(ENV["PRICE_CENTS"]) if ENV["PRICE_CENTS"].present?
    changes[:annual_price_cents] = Integer(ENV["ANNUAL_PRICE_CENTS"]) if ENV["ANNUAL_PRICE_CENTS"].present?
    changes[:included_seats] = Integer(ENV["SEATS"]) if ENV["SEATS"].present?
    changes[:limits] = JSON.parse(ENV["LIMITS"]) if ENV["LIMITS"].present?
    if ENV["FEATURES_FROM"].present?
      base = Plan.find_by(slug: ENV["FEATURES_FROM"]) || abort("No plan #{ENV['FEATURES_FROM']} to copy features from")
      changes[:features] = base.features || {}
    end

    if plan.new_record?
      abort "NAME is required" unless changes[:name]
      abort "PRICE_CENTS is required" unless changes[:price_cents]
      changes[:features] ||= Plan.find_by(slug: "enterprise")&.features || {}
      defaults = { annual_price_cents: 0, included_seats: -1, limits: {} }
      changes = defaults.merge(changes, trial_days: 0, included_workspaces: -1, listed: false, active: true)
    else
      # The amount is checked against Stripe only when a price is bound, and
      # subscribers are matched to the plan by that price.
      { price_cents: plan.stripe_monthly_price_id, annual_price_cents: plan.stripe_annual_price_id }.each do |attribute, bound|
        next unless bound.present? && changes.key?(attribute) && changes[attribute] != plan[attribute]
        abort "#{slug} already has a Stripe price bound for #{attribute}; create a plan with a new SLUG for new terms"
      end
      if !plan.active?
        # Deactivating a plan is how every outstanding offer for it is withdrawn.
        if ENV["REACTIVATE"] == "1"
          changes[:active] = true
        else
          warn "#{slug} is inactive and stays inactive; pass REACTIVATE=1 to make it purchasable again"
        end
      end
    end

    plan.update!(changes)
    puts "PLAN_SAVED #{JSON.generate(plan.slice(:id, :slug, :price_cents, :included_seats, :limits, :listed, :active))}"
  rescue ActiveRecord::RecordInvalid, ArgumentError, JSON::ParserError => error
    abort error.message
  end

  desc "Record a Stripe price on a plan after checking it against the plan " \
       "(PLAN=slug PRICE_ID=price_... INTERVAL=monthly|annual)"
  task bind_price: :environment do
    plan = Plan.find_by!(slug: ENV.fetch("PLAN") { abort "PLAN is required" })
    result = PlanPriceBinding.new(plan: plan, interval: ENV.fetch("INTERVAL", "monthly"),
      price_id: ENV.fetch("PRICE_ID") { abort "PRICE_ID is required" }).bind!
    puts "PLAN_PRICE_BOUND #{JSON.generate(result)}"
  rescue PlanPriceBinding::Mismatch => error
    abort error.message
  end

  desc "Print a private checkout link for one workspace's owner " \
       "(ACCOUNT_ID= PLAN=slug [INTERVAL=monthly] [BILLING_STARTS_ON=YYYY-MM-DD] [EXPIRES_IN_DAYS=14])"
  task offer_link: :environment do
    account = Account.find(ENV.fetch("ACCOUNT_ID") { abort "ACCOUNT_ID is required" })
    plan = Plan.find_by!(slug: ENV.fetch("PLAN") { abort "PLAN is required" })
    starts_on = ENV["BILLING_STARTS_ON"].presence&.then { |value| Date.iso8601(value) }
    expires_in = Integer(ENV.fetch("EXPIRES_IN_DAYS", "14")).days

    offer = PlanOffer.issue(account: account, plan: plan, interval: ENV.fetch("INTERVAL", "monthly"),
      billing_starts_on: starts_on, expires_in: expires_in)
    warn "Offer #{offer.id} for workspace #{account.id} (owner user #{account.owner_id}): #{plan.slug} #{offer.interval}, " \
         "billing starts #{offer.billing_starts_at&.to_date || 'at checkout'}, link expires #{offer.expires_at.to_date}"
    puts "PLAN_OFFER_URL #{offer.url}"
  rescue PlanOffer::Invalid, ArgumentError => error
    abort error.message
  end

  desc "List offer links and their state ([ACCOUNT_ID=])"
  task offers: :environment do
    offers = PlanOffer.includes(:plan).order(:id)
    offers = offers.where(account_id: ENV["ACCOUNT_ID"]) if ENV["ACCOUNT_ID"].present?
    offers.each do |offer|
      row = { id: offer.id, account_id: offer.account_id, plan: offer.plan.slug, interval: offer.interval,
        price_cents: offer.price_cents, billing_starts_on: offer.billing_starts_at&.to_date,
        expires_on: offer.expires_at.to_date, status: offer.status }
      puts "PLAN_OFFER #{JSON.generate(row)}"
    end
  end

  desc "Withdraw one offer link and its open Checkout session (OFFER_ID=); its plan and other offers are untouched"
  task revoke_offer: :environment do
    offer = PlanOffer.find_by(id: ENV.fetch("OFFER_ID") { abort "OFFER_ID is required" }) || abort("No such offer")
    begin
      offer.revoke!
    rescue Stripe::StripeError => error
      warn "The offer is revoked, but its open Checkout session could not be expired " \
           "(#{error.class.name}); check the workspace's sessions in Stripe"
    end
    puts "PLAN_OFFER_REVOKED #{JSON.generate(id: offer.id, account_id: offer.account_id, status: offer.status)}"
  end
end
