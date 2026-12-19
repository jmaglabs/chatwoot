class EnqueueValidateOpenaiHooksJob < ActiveRecord::Migration[7.1]
  # The OpenAI integration and its job were removed: there is no key left to check.
  def up; end

  def down; end
end
