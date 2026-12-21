# The emoji reactions of a message: at most one of the customer and one of the
# company, as in WhatsApp. See MessageReaction.
class CreateMessageReactions < ActiveRecord::Migration[7.1]
  def change
    create_table :message_reactions do |t|
      t.references :account, null: false, foreign_key: { on_delete: :cascade }
      t.references :message, null: false, index: false, foreign_key: { on_delete: :cascade }
      t.integer :side, null: false
      # Empty: the reaction was removed. The row stays, so a late webhook does not bring it back.
      t.string :emoji, limit: 64
      t.references :user, foreign_key: { on_delete: :nullify }
      # What the channel last confirmed: a change it refuses goes back to it.
      t.string :confirmed_emoji, limit: 64
      t.references :confirmed_user, index: false, foreign_key: { to_table: :users, on_delete: :nullify }
      t.integer :status, null: false, default: 0
      t.text :error
      t.string :source_id
      t.datetime :reacted_at
      t.timestamps
    end

    add_index :message_reactions, [:message_id, :side], unique: true
    add_index :message_reactions, :source_id
  end
end
