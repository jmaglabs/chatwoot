# Atendimento > Comentários do Instagram: the posts of an Instagram inbox and
# the comments people leave on them, as the webhook and the API of Instagram
# tell. `external_id` is unique per inbox: a comment told twice is kept once.
class CreateInstagramPostsAndComments < ActiveRecord::Migration[7.1]
  def change
    create_table :instagram_posts do |t|
      t.references :account, null: false, foreign_key: { on_delete: :cascade }
      t.references :inbox, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.string :external_id, null: false
      t.text :caption
      t.string :media_type, limit: 40
      t.string :product_type, limit: 40
      t.text :permalink
      t.text :thumbnail_url
      t.datetime :posted_at
      t.integer :comments_count, null: false, default: 0
      t.integer :like_count
      t.datetime :comments_synced_at
      t.timestamps
    end
    add_index :instagram_posts, [:inbox_id, :external_id], unique: true
    add_index :instagram_posts, [:inbox_id, :posted_at]

    create_comments
  end

  private

  def create_comments # rubocop:disable Metrics/MethodLength
    create_table :instagram_comments do |t|
      t.references :account, null: false, foreign_key: { on_delete: :cascade }
      t.references :inbox, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.references :instagram_post, null: false, foreign_key: { on_delete: :cascade }
      t.string :external_id, null: false
      # The comment it replies to; nil in a comment made on the post itself.
      t.string :parent_external_id
      t.string :from_external_id
      t.string :username
      t.text :text
      t.boolean :from_me, null: false, default: false
      t.boolean :live, null: false, default: false
      t.boolean :hidden, null: false, default: false
      t.integer :like_count, null: false, default: 0
      t.datetime :commented_at, null: false
      # In a comment made on the post: the last comment of its thread.
      t.datetime :last_activity_at, null: false
      t.datetime :answered_at
      t.datetime :private_replied_at
      t.datetime :deleted_at
      # Who wrote it from here, and the conversation of its private reply.
      t.references :user, foreign_key: { on_delete: :nullify }
      t.references :conversation, foreign_key: { on_delete: :nullify }
      t.timestamps
    end
    add_index :instagram_comments, [:inbox_id, :external_id], unique: true
    add_index :instagram_comments, [:inbox_id, :parent_external_id]
    add_index :instagram_comments, [:inbox_id, :last_activity_at], where: 'parent_external_id IS NULL',
                                                                   name: 'index_instagram_comments_on_threads'
    add_index :instagram_comments, [:inbox_id, :instagram_post_id], name: 'index_instagram_comments_awaiting_reply',
                                                                    where: 'NOT from_me AND answered_at IS NULL'
  end
end
