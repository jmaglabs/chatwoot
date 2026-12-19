# Files of the knowledge base and the pieces of their text. New tables only: the
# articles stay as they are.
class CreateCrmKnowledgeFiles < ActiveRecord::Migration[7.1]
  def change
    create_files
    create_chunks
  end

  private

  def create_files
    create_table :crm_knowledge_files do |t|
      t.references :account, null: false, foreign_key: { on_delete: :cascade }
      t.string :name, null: false, limit: 255
      t.string :kind, null: false, limit: 10
      t.bigint :byte_size, null: false
      t.string :status, null: false, limit: 20, default: 'reading'
      t.string :failure, limit: 40
      t.boolean :active, null: false, default: true
      t.integer :chars, null: false, default: 0
      t.integer :pages
      t.integer :image_pages
      t.integer :read_attempts, null: false, default: 0
      t.references :created_by, foreign_key: { to_table: :users, on_delete: :nullify }
      t.timestamps
      t.index [:read_attempts, :id], where: "status = 'reading'", name: 'index_crm_knowledge_files_waiting'
    end
  end

  # Written once, with the file: no timestamps of its own.
  def create_chunks
    create_table :crm_knowledge_chunks do |t| # rubocop:disable Rails/CreateTableWithTimestamps
      t.references :account, null: false, foreign_key: { on_delete: :cascade }
      t.references :crm_knowledge_file, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.integer :position, null: false
      t.string :heading, limit: 300
      t.text :content, null: false
      t.tsvector :search
      t.index [:crm_knowledge_file_id, :position], unique: true, name: 'index_crm_knowledge_chunks_on_file_and_position'
      t.index :search, using: :gin
    end
  end
end
