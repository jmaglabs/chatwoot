# Cérebro: a file of the knowledge base is separated into topics by the AI; a person confirms them, the topics
# become articles and the file is erased. `topics_draft` keeps what is waiting to be confirmed; `file_name` says
# which file an article came from.
#
# Going back: the previous image ignores the columns, so only the image goes back. Files still waiting to be
# confirmed (status 'review') are not read by the AI there either. Dropping the columns (db:rollback) loses the
# topics not yet confirmed.
class AddTopicsToCrmKnowledge < ActiveRecord::Migration[7.1]
  def change
    add_column :crm_knowledge_files, :topics_draft, :jsonb
    add_column :crm_knowledge_items, :file_name, :string, limit: 255
  end
end
