namespace :facebook_pages do
  desc 'Subscribe a connected Facebook Page again, after Channel::FacebookPage::SUBSCRIBED_FIELDS changes. Options: INBOX_ID'
  task resubscribe: :environment do
    inbox = Inbox.where(channel_type: 'Channel::FacebookPage').find(ENV.fetch('INBOX_ID'))
    inbox.channel.subscribe!
    puts "Inbox #{inbox.id} subscribed to #{Channel::FacebookPage::SUBSCRIBED_FIELDS.join(', ')}"
  end
end
