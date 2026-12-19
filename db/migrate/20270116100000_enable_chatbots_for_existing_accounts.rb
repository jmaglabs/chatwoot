# Turns the Chatbot resource (Super Admin > account > Recursos) on for every
# existing account. Nothing changes for customers: a chatbot only answers in an
# inbox after an administrator publishes it and chooses it there. New accounts
# get it from the feature defaults. Safe to run again.
class EnableChatbotsForExistingAccounts < ActiveRecord::Migration[8.0]
  disable_ddl_transaction!

  def up
    Account.not_feature_chatbots.in_batches(of: 1000) do |batch|
      # FlagShihTzu keeps the other flags; a bulk update skips per-account validations and callbacks.
      batch.update_all(Account.set_flag_sql(:feature_chatbots, true)) # rubocop:disable Rails/SkipsModelValidations
    end
  end

  def down
    # Keep the resource as it is.
  end
end
