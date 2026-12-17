# The inbox API no longer sends the WhatsApp app secret (an administrator fetches it on demand). Browsers keep
# the inbox list cached until the account's `inbox` cache key changes, so bump it: every open dashboard then
# fetches the inboxes again and drops the cached copy. Only the cache key changes: no data is touched.
class RefreshInboxCacheKeysWithoutSecrets < ActiveRecord::Migration[7.1]
  def up
    Account.find_each { |account| account.update_cache_key('inbox') }
  end

  def down; end
end
