class AddConversationIndexToCrmAiAuditReviews < ActiveRecord::Migration[7.1]
  disable_ddl_transaction!

  # The panel of a conversation shows its ratings (Crm::Ai::AuditReviews, conversation).
  def change
    add_index :crm_ai_audit_reviews, :conversation_id, algorithm: :concurrently, if_not_exists: true
  end
end
