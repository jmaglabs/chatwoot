# Per inbox, off by default: while an AI agent prepares its answer, the customer
# sees "typing…" on WhatsApp (Cloud API or WAHA). See Crm::AiAgents::CustomerTyping.
class AddAiTypingIndicatorToInboxes < ActiveRecord::Migration[7.1]
  def change
    add_column :inboxes, :ai_typing_indicator, :boolean, null: false, default: false
  end
end
