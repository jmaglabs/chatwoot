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
#  ai_voice_settings :jsonb            default({}), not null
#  menu_settings     :jsonb            default({}), not null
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
# ai_voice_settings: "Voz da IA" (TwilioVoice::Ai::Settings): opening message, voice and limits. Whether the AI answers
# is chosen only in "Quem atende" of the inbox (#ai_voice_on?).
# menu_settings: "Menu de atendimento" by keys (TwilioVoice::MenuSettings, TwilioVoiceMenu), off by default; with a menu
# on, the menu answers first and the AI only talks when a key sends the call to it.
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
                    :recording_enabled, :ring_seconds, { ai_voice_settings: TwilioVoice::Ai::Settings::KEYS },
                    { menu_settings: TwilioVoice::MenuSettings::KEYS }].freeze

  encrypts :auth_token
  encrypts :api_key_secret

  validate :encryption_available, if: -> { new_record? || auth_token_changed? || api_key_secret_changed? }
  validates :phone_number, presence: true, uniqueness: true, format: { with: E164 }
  validates :auth_token, :api_key_secret, presence: true
  validates :ring_seconds, inclusion: { in: RING_SECONDS }
  validates :webhook_token, presence: true, uniqueness: true
  validate :sid_formats
  validate :menus_of_account

  before_validation :normalize_fields
  before_validation :ensure_webhook_token, on: :create

  def name
    'Twilio Voice'
  end

  # A partial save (only `voice`, say) keeps the other values.
  def ai_voice_settings=(value)
    value = value.respond_to?(:to_unsafe_h) ? value.to_unsafe_h : value.to_h
    super(TwilioVoice::Ai::Settings.normalize(self[:ai_voice_settings].to_h.merge(value.stringify_keys)))
  end

  def ai_voice
    TwilioVoice::Ai::Settings.new(ai_voice_settings)
  end

  # The AI answers the calls when "Quem atende" of the inbox has an AI agent or a router (the only switch; "Nenhum"
  # rings the team). TwilioVoice::Ai::Setup#problem still says why it cannot answer now (agent off, out of hours...).
  def ai_voice_on?
    return false if inbox.nil? || inbox.external_bot_active?

    CrmAiAgentInbox.exists?(inbox_id: inbox.id) || CrmAiRouterInbox.exists?(inbox_id: inbox.id)
  end

  def menu_settings=(value)
    value = value.respond_to?(:to_unsafe_h) ? value.to_unsafe_h : value.to_h
    super(TwilioVoice::MenuSettings.normalize(self[:menu_settings].to_h.merge(value.stringify_keys)))
  end

  def menu
    TwilioVoice::MenuSettings.new(menu_settings)
  end

  def menu_ids
    menu.menu_ids
  end

  # Where Twilio opens the audio WebSocket of a call the AI answers (TwilioVoice::Ai::StreamEndpoint).
  def media_stream_url
    "#{ENV.fetch('FRONTEND_URL', '').chomp('/').sub(/\Ahttp/, 'ws')}/twilio/voice/#{webhook_token}/media_stream"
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
  # `timeout` (seconds) for quick checks that must not hold a request; nil keeps the gem's default.
  def rest_client(timeout: nil)
    http_client = Twilio::HTTP::Client.new(timeout: timeout) if timeout
    Twilio::REST::Client.new(api_key_sid, api_key_secret, account_sid, nil, http_client)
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

  # extra: more query values of the step, such as the menu and step of a <Gather> (signed by Twilio with the URL).
  def callback_url(action, call = nil, **extra)
    base = "#{ENV.fetch('FRONTEND_URL', '').chomp('/')}/twilio/voice/#{webhook_token}/#{action}"
    query = (call ? { call_id: call.id } : {}).merge(extra)
    query.empty? ? base : "#{base}?#{URI.encode_www_form(query)}"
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

  # The menus must be of this account; "message" after hours needs the message.
  def menus_of_account
    ids = menu_ids
    errors.add(:menu_settings, :invalid) if ids.any? && TwilioVoiceMenu.where(id: ids, account_id: account_id).count != ids.uniq.size
    after_hours_missing = { 'menu' => menu.after_hours_menu_id.nil?, 'message' => menu.after_hours_message.blank? }[menu.after_hours]
    errors.add(:menu_settings, :invalid) if menu.enabled? && after_hours_missing
  end

  def sid_formats
    SID_FORMATS.each do |attr, format|
      errors.add(attr, :invalid) unless format.match?(self[attr].to_s)
    end
  end
end
