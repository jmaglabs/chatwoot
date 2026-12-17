# The single WhatsApp webhook (#158) changed what the inbox API returns: the single
# callback URL and only the last digits of the API key. Browsers keep the inbox list
# cached until the account's `inbox` cache key changes (up to 72 hours), so they would
# still show the old per-number URL. Bumping that key makes every open dashboard
# fetch the inboxes again. Only the cache key changes: no data is touched.
class RefreshInboxCacheKeys < ActiveRecord::Migration[7.1]
  def up
    Account.find_each { |account| account.update_cache_key('inbox') }
  end

  def down; end
end
