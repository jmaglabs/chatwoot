# The inbox payload tells whether the WhatsApp webhook verify token is set in Super Admin. Until now, saving that token
# did not change the `inbox` cache key, so browsers kept a copy that says "no token yet". Bump the key once: every
# dashboard then fetches the inboxes again. Only the cache key changes: no data is touched.
class RefreshInboxCacheKeysForWebhookToken < ActiveRecord::Migration[7.1]
  def up
    Account.find_each { |account| account.update_cache_key('inbox') }
  end

  def down; end
end
