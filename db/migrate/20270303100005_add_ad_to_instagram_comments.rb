# A comment made on an ad: Meta tells which one (`ad_id` and `ad_title`) only in the webhook.
class AddAdToInstagramComments < ActiveRecord::Migration[7.1]
  def change
    change_table :instagram_comments, bulk: true do |t|
      t.string :ad_external_id
      t.string :ad_title
    end
  end
end
