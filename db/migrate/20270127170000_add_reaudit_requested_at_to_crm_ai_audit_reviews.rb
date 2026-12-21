# Auditoria da IA > Conversas: an administrator may mark a rated conversation
# to be rated again. The next audit of that day rates it again (and keeps the
# old rating when the new one fails), then clears the mark.
class AddReauditRequestedAtToCrmAiAuditReviews < ActiveRecord::Migration[7.1]
  def change
    add_column :crm_ai_audit_reviews, :reaudit_requested_at, :datetime
  end
end
