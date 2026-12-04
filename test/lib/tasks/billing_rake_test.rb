# frozen_string_literal: true

require "test_helper"
require "rake"

class BillingRakeTest < ActiveSupport::TestCase
  setup do
    Rails.application.load_tasks unless Rake::Task.task_defined?("billing:create_plan")
    Plan.create!(name: "Enterprise", slug: "enterprise", price_cents: 26_900, features: { "sso" => true })
  end

  def create_plan(env)
    previous = ENV.to_h.slice(*env.keys)
    env.each { |key, value| ENV[key] = value }
    output, = capture_io { Rake::Task["billing:create_plan"].execute }
    output
  ensure
    env.each_key { |key| ENV[key] = previous[key] }
  end

  test "creates an unlisted plan with its limits and the base plan's features, and updates it on a rerun" do
    create_plan("SLUG" => "team-flat", "NAME" => "Team Flat", "PRICE_CENTS" => "75000",
      "LIMITS" => '{"traces":-1,"retention_days":400}')
    create_plan("SLUG" => "team-flat", "NAME" => "Team Flat", "PRICE_CENTS" => "80000")

    plan = Plan.find_by!(slug: "team-flat")
    assert_not plan.listed?
    assert_equal 80_000, plan.price_cents
    assert_equal(-1, plan.included_seats)
    assert_equal({}, plan.limits)
    assert plan.feature?("sso")
  end

  test "refuses to change a listed plan or save unknown limits" do
    assert_raises(SystemExit) { create_plan("SLUG" => "enterprise", "NAME" => "Changed", "PRICE_CENTS" => "1") }
    assert_equal "Enterprise", Plan.find_by!(slug: "enterprise").name

    assert_raises(SystemExit) do
      create_plan("SLUG" => "team-flat", "NAME" => "Team Flat", "PRICE_CENTS" => "75000", "LIMITS" => '{"seats":3}')
    end
    assert_nil Plan.find_by(slug: "team-flat")
  end
end
