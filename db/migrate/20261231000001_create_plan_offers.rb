# frozen_string_literal: true

# Offer links become rows, so one can be revoked, is used once, and leaves a
# record of what was offered to whom. accounts.checkout_key names what the
# workspace's open Checkout session was opened for (a public plan price, one
# offer and its billing start, or the founder price), so a session is reused
# only for the same thing.
class CreatePlanOffers < ActiveRecord::Migration[8.2]
  def change
    create_table :plan_offers do |t|
      t.references :account, null: false, foreign_key: true
      t.references :plan, null: false, foreign_key: true
      t.string :interval, null: false
      t.string :stripe_price_id, null: false
      t.integer :price_cents, null: false
      t.datetime :billing_starts_at
      t.datetime :expires_at, null: false
      t.datetime :revoked_at
      t.datetime :redeemed_at
      t.timestamps
    end

    add_column :accounts, :checkout_key, :string
  end
end
