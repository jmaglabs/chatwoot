# == Schema Information
#
# Table name: channel_facebook_pages
#
#  id                :integer          not null, primary key
#  messenger_profile :jsonb            not null
#  page_access_token :string           not null
#  user_access_token :string           not null
#  created_at        :datetime         not null
#  updated_at        :datetime         not null
#  account_id        :integer          not null
#  instagram_id      :string
#  page_id           :string           not null
#
# Indexes
#
#  index_channel_facebook_pages_on_page_id                 (page_id)
#  index_channel_facebook_pages_on_page_id_and_account_id  (page_id,account_id) UNIQUE
#

class Channel::FacebookPage < ApplicationRecord
  include Channelable
  include Reauthorizable

  # TODO: Remove guard once encryption keys become mandatory (target 3-4 releases out).
  if Chatwoot.encryption_configured?
    encrypts :page_access_token
    encrypts :user_access_token
  end

  self.table_name = 'channel_facebook_pages'

  # What Meta tells us about the page. Each one also has to be on in the webhook of the app.
  # https://developers.facebook.com/docs/messenger-platform/reference/webhook-events
  # https://developers.facebook.com/docs/graph-api/webhooks/reference/page/ (feed: the comments of the posts)
  SUBSCRIBED_FIELDS = %w[
    messages message_deliveries message_echoes message_reads standby messaging_handovers messaging_postbacks message_reactions
    messaging_referrals feed
  ].freeze

  # The comments of the page are off: the page is here only for the chats of Messenger, in Conversations. Nothing of them is
  # shown, kept or answered. Turning them on again also needs the page back in useInstagramCommentsAccess.js.
  READS_COMMENTS = false

  validates :page_id, uniqueness: { scope: :account_id }

  after_create_commit :subscribe
  before_destroy :clear_messenger_profile, :unsubscribe

  def name
    'Facebook'
  end

  # For Instagram::GraphClient, which talks to the Graph API in the name of the inbox.
  def access_token
    page_access_token
  end

  def base_uri
    "https://graph.facebook.com/#{GlobalConfigService.load('FACEBOOK_API_VERSION', 'v18.0')}"
  end

  def create_contact_inbox(instagram_id, name)
    @contact_inbox = ::ContactInboxWithContactBuilder.new({
                                                            source_id: instagram_id,
                                                            inbox: inbox,
                                                            contact_attributes: { name: name }
                                                          }).perform
  end

  def find_message_by_source_id(source_id)
    inbox.messages.find_by(source_id: source_id) if source_id.present?
  end

  def reads_comments?
    READS_COMMENTS
  end

  def comments_api
    Instagram::Comments::FacebookApi.new(self)
  end

  def subscribe
    subscribe!
  rescue StandardError => e
    Rails.logger.debug { "Rescued: #{e.inspect}" }
    true
  end

  # Again when SUBSCRIBED_FIELDS change: `rake facebook_pages:resubscribe INBOX_ID=1`.
  def subscribe!
    Facebook::Messenger::Subscriptions.subscribe(access_token: page_access_token, subscribed_fields: SUBSCRIBED_FIELDS)
  end

  def unsubscribe
    Facebook::Messenger::Subscriptions.unsubscribe(access_token: page_access_token)
  rescue StandardError => e
    Rails.logger.debug { "Rescued: #{e.inspect}" }
    true
  end

  private

  # Nobody answers here any more: the menu and the questions leave the page too.
  def clear_messenger_profile
    Facebook::MessengerProfile.new(self).take_down
  rescue Instagram::GraphClient::Error => e
    Rails.logger.warn("[Messenger profile] stays on the page: #{e.kind}")
  end
end
