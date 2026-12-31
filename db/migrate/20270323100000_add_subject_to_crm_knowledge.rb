# Cérebro: the subject a person files each piece of what the AI knows under. Only the screen reads it.
#
# Going back: the previous image ignores the columns, so only the image goes back. Dropping them (db:rollback) loses
# the subjects chosen and nothing else.
class AddSubjectToCrmKnowledge < ActiveRecord::Migration[7.1]
  def change
    add_column :crm_knowledge_items, :subject, :string, limit: 20
    add_column :crm_knowledge_files, :subject, :string, limit: 20
    add_column :crm_company_memories, :subject, :string, limit: 20
  end
end
