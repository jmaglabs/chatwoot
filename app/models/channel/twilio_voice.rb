# == Schema Information
#
# Table name: channel_twilio_voice
#
#  id                :bigint           not null, primary key
#  account_sid       :string           not null
#  api_key_secret    :text             not null
#  api_key_sid       :string           not null
#  auth_token        :text             not null
#  phone_number      :string           not null
#  recording_enabled :boolean          default(FALSE), not null
#  ring_seconds      :integer          default(25), not null
#  twiml_app_sid     :string           not null
#  webhook_token     :string           not null
#  created_at        :datetime         not null
#  updated_at        :datetime         not null
#  account_id        :integer          not null
#
# Indexes
#
#  index_channel_twilio_voice_on_account_id     (account_id)
#  index_channel_twilio_voice_on_phone_number   (phone_number) UNIQUE
#  index_channel_twilio_voice_on_webhook_token  (webhook_token) UNIQUE
#

# "Ligação (Twilio)" inbox: one Twilio phone number answered and dialed from the browser
# (Twilio Voice JS SDK). An account can have many of these inboxes, each with its own
# Twilio credentials and number. Written for the JMAG Labs fork, outside enterprise/.
#
# Credentials:
#   auth_token      validates the X-Twilio-Signature of the webhooks (Twilio signs with it)
#   api_key_sid/api_key_secret
#                   sign the agents' access tokens and call the REST API (transfer, hang-up, recordings)
#   twiml_app_sid   TwiML App whose Voice URL points to /twilio/voice/outbound
# auth_token and api_key_secret are encrypted with Active Record encryption. Without the
# ACTIVE_RECORD_ENCRYPTION_* keys the inbox cannot be created: secrets are never stored in plain text.
class Channel::TwilioVoice < ApplicationRecord
  include Channelable

  self.table_name = 'channel_twilio_voice'

  E164 = /\A\+[1-9]\d{7,14}\z/
  RING_SECONDS = (10..60)
  ACCESS_TOKEN_TTL = 3600
  SID_FORMATS = { account_sid: /\AAC[0-9a-f]{32}\z/i, api_key_sid: /\ASK[0-9a-f]{32}\z/i, twiml_app_sid: /\AAP[0-9a-f]{32}\z/i }.freeze

  EDITABLE_ATTRS = [:phone_number, :account_sid, :auth_token, :api_key_sid, :api_key_secret, :twiml_app_sid,
                    :recording_enabled, :ring_seconds].freeze

  encrypts :auth_token
  encrypts :api_key_secret

  validate :encryption_available, if: -> { new_record? || auth_token_changed? || api_key_secret_changed? }
  validates :phone_number, presence: true, uniqueness: true, format: { with: E164 }
  validates :auth_token, :api_key_secret, presence: true
  validates :ring_seconds, inclusion: { in: RING_SECONDS }
  validates :webhook_token, presence: true, uniqueness: true
  validate :sid_formats

  before_validation :normalize_fields
  before_validation :ensure_webhook_token, on: :create

  def name
    'Twilio Voice'
  end

  # The settings form sends the secrets back blank (they are never shown): blank keeps the stored value.
  def auth_token=(value)
    super(value) unless persisted? && value.blank?
  end

  def api_key_secret=(value)
    super(value) unless persisted? && value.blank?
  end

  # Calls need the encryption keys (credentials) and the public URL Twilio calls back (FRONTEND_URL).
  def self.available?
    encryption_ready? && ENV.fetch('FRONTEND_URL', '').present?
  end

  def self.encryption_ready?
    Chatwoot.encryption_configured?
  end

  # REST client authenticated with the API key, never with the account's auth token.
  def rest_client
    Twilio::REST::Client.new(api_key_sid, api_key_secret, account_sid)
  end

  # Identity of an agent in the access token; the outbound webhook trusts only this (From = client:<identity>).
  def self.identity_for(user, account_id)
    "cw_#{account_id}_#{user.id}"
  end

  def self.user_id_from_identity(from, account_id)
    match = from.to_s.delete_prefix('client:').match(/\Acw_(\d+)_(\d+)\z/)
    return if match.blank? || match[1].to_i != account_id

    match[2].to_i
  end

  # URLs to paste in the Twilio Console (shown to admins in the inbox settings).
  def webhook_urls
    base = ENV.fetch('FRONTEND_URL', '').chomp('/')
    {
      twiml_app_voice_url: "#{base}/twilio/voice/outbound",
      number_voice_url: "#{base}/twilio/voice/#{webhook_token}/incoming",
      number_status_callback_url: "#{base}/twilio/voice/#{webhook_token}/status"
    }
  end

  def callback_url(action, call = nil)
    base = "#{ENV.fetch('FRONTEND_URL', '').chomp('/')}/twilio/voice/#{webhook_token}/#{action}"
    call ? "#{base}?call_id=#{call.id}" : base
  end

  # Access token of the Voice JS SDK, signed with the API key secret. Outgoing only: the browser never
  # registers for incoming calls; it joins a received call through the TwiML App (see TwilioVoice::Twiml).
  def access_token_for(user)
    grant = Twilio::JWT::AccessToken::VoiceGrant.new
    grant.outgoing_application_sid = twiml_app_sid
    token = Twilio::JWT::AccessToken.new(account_sid, api_key_sid, api_key_secret, [grant],
                                         identity: self.class.identity_for(user, account_id), ttl: ACCESS_TOKEN_TTL)
    token.to_jwt
  end

  private

  def encryption_available
    errors.add(:base, :encryption_unavailable, message: 'encryption_unavailable') unless self.class.encryption_ready?
  end

  def normalize_fields
    self.phone_number = phone_number.to_s.gsub(/[^\d+]/, '').presence
    %i[account_sid api_key_sid twiml_app_sid].each { |attr| self[attr] = self[attr].to_s.strip.presence }
  end

  def ensure_webhook_token
    self.webhook_token ||= SecureRandom.urlsafe_base64(24)
  end

  def sid_formats
    SID_FORMATS.each do |attr, format|
      errors.add(attr, :invalid) unless format.match?(self[attr].to_s)
    end
  end
end
