json.payload @inboxes do |inbox|
  channel = inbox.channel
  json.id inbox.id
  json.name inbox.name
  json.email channel.try(:email)
  json.unread_count @unread_counts[inbox.id] || 0
  json.needs_reconnect Webmail::Access.needs_reconnect?(inbox)
  json.sync Webmail::SyncStatus.for(inbox) if channel.is_a?(Channel::Email) && channel.imap_enabled?
  json.remote_folders @reads_whole_inbox && channel.is_a?(Channel::Email) && channel.imap_enabled?
end

json.meta do
  json.total_unread @unread_counts.values.sum
  json.can_connect @can_connect
end
