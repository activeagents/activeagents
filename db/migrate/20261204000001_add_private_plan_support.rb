# frozen_string_literal: true

# Unlisted plans (offered privately by link) and per-plan limits, so a new
# negotiated plan is a row rather than a code change. accounts.checkout_price_id
# and checkout_session_id record the workspace's open Checkout session, so an
# offer never reuses a session opened for a different plan, and the old one
# is expired rather than left open beside it.
class AddPrivatePlanSupport < ActiveRecord::Migration[8.2]
  def change
    add_column :plans, :listed, :boolean, default: true, null: false
    add_column :plans, :limits, :jsonb, default: {}, null: false
    add_column :accounts, :checkout_price_id, :string
    add_column :accounts, :checkout_session_id, :string
  end
end
