# The Unified Login of an Instagram inbox may also read the ad costs, without a
# pasted token: which login the account uses, and whether Meta says it has
# `ads_read`. The token itself stays only in the channel.
class AddInstagramLoginToCrmMetaConnections < ActiveRecord::Migration[7.1]
  def change
    add_reference :crm_meta_connections, :ads_channel, foreign_key: { to_table: :channel_instagram, on_delete: :nullify }
    add_column :crm_meta_connections, :ads_login_permission, :string, limit: 20, null: false, default: 'unchecked'
  end
end
