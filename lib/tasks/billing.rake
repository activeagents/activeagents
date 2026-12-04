# frozen_string_literal: true

namespace :billing do
  desc "Create or update an unlisted plan sold only through offer links " \
       "(SLUG= NAME= PRICE_CENTS= [SEATS=-1] [LIMITS='{\"traces\":-1}'] [FEATURES_FROM=enterprise])"
  task create_plan: :environment do
    slug = ENV.fetch("SLUG") { abort "SLUG is required" }
    plan = Plan.find_or_initialize_by(slug: slug)
    abort "#{slug} is a listed plan; edit it in db/seeds.rb" if plan.persisted? && plan.listed?
    base = Plan.find_by(slug: ENV.fetch("FEATURES_FROM", "enterprise"))
    plan.assign_attributes(name: ENV.fetch("NAME") { abort "NAME is required" },
      price_cents: Integer(ENV.fetch("PRICE_CENTS") { abort "PRICE_CENTS is required" }),
      annual_price_cents: Integer(ENV.fetch("ANNUAL_PRICE_CENTS", "0")), trial_days: 0,
      included_seats: Integer(ENV.fetch("SEATS", "-1")), included_workspaces: -1,
      limits: JSON.parse(ENV.fetch("LIMITS", "{}")), features: base&.features || {},
      listed: false, active: true)
    plan.save!
    puts "PLAN_SAVED #{JSON.generate(plan.slice(:id, :slug, :price_cents, :included_seats, :limits, :listed))}"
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
    expires_in = ENV.fetch("EXPIRES_IN_DAYS", "14").to_i.days

    offer = PlanOffer.issue(account: account, plan: plan, interval: ENV.fetch("INTERVAL", "monthly"),
      billing_starts_on: starts_on, expires_in: expires_in)
    warn "Offer for workspace #{account.id} (owner user #{account.owner_id}): #{plan.slug} #{offer.interval}, " \
         "billing starts #{offer.billing_starts_at&.to_date || 'at checkout'}, link expires #{offer.expires_at.to_date}"
    puts "PLAN_OFFER_URL #{offer.url}"
  rescue PlanOffer::Invalid => error
    abort error.message
  end
end
