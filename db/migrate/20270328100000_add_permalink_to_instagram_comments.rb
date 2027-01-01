class AddPermalinkToInstagramComments < ActiveRecord::Migration[7.1]
  def change
    add_column :instagram_comments, :permalink, :text
  end
end
