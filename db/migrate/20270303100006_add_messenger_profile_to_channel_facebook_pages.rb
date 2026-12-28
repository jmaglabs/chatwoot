# Greeting, ready questions and fixed menu of the page on Messenger (Facebook::MessengerProfile). Empty: never turned on.
class AddMessengerProfileToChannelFacebookPages < ActiveRecord::Migration[7.1]
  def change
    add_column :channel_facebook_pages, :messenger_profile, :jsonb, default: {}, null: false
  end
end
