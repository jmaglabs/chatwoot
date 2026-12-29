# == Schema Information
#
# Table name: crm_meta_connections
#
#  id                   :bigint           not null, primary key
#  access_token         :text
#  ads_login_permission :string(20)       default("unchecked"), not null
#  ads_permission       :string(20)       default("unchecked"), not null
#  currency             :string(3)        default("BRL"), not null
#  enabled              :boolean          default(FALSE), not null
#  last_test_at         :datetime
#  last_test_message    :string(255)
#  last_test_status     :string(20)
#  ldu_enabled          :boolean          default(FALSE), not null
#  terms_accepted_at    :datetime
#  terms_version        :string(20)
#  test_event_code      :string(64)
#  test_mode            :boolean          default(FALSE), not null
#  token_checked_at     :datetime
#  token_error          :string(255)
#  token_status         :string(30)       default("missing"), not null
#  created_at           :datetime         not null
#  updated_at           :datetime         not null
#  account_id           :bigint           not null
#  ads_channel_id       :bigint
#  terms_accepted_by_id :bigint
#
# Indexes
#
#  index_crm_meta_connections_on_account_id      (account_id) UNIQUE
#  index_crm_meta_connections_on_ads_channel_id  (ads_channel_id)
#
# Foreign Keys
#
#  fk_rails_...  (account_id => accounts.id) ON DELETE => cascade
#  fk_rails_...  (ads_channel_id => channel_instagram.id) ON DELETE => nullify
#  fk_rails_...  (terms_accepted_by_id => users.id) ON DELETE => nullify
#

# Meta Conversions API (CAPI) settings of one account. The account is the
# owner: it pastes its own token, accepts the data terms and turns sending on.
# The token is encrypted and never leaves the server (not in the API answer,
# not in the logs). Nothing goes to Meta while #ready? is false.
class CrmMetaConnection < ApplicationRecord
  logs_activity only: %i[access_token enabled test_mode ldu_enabled ads_channel_id terms_accepted_at]

  # Bump when the text of the data terms (dashboard i18n META_CAPI.PRIVACY) changes:
  # the account has to accept the new text before sending again.
  TERMS_VERSION = '2026-12-18'.freeze
  TOKEN_STATUSES = %w[missing unchecked ok invalid missing_permission error].freeze
  # Whether the token can read ads (`ads_read`), apart from the CAPI permissions.
  ADS_PERMISSIONS = %w[unchecked ok missing].freeze
  TEST_STATUSES = %w[ok failed].freeze
  MAX_TOKEN_LENGTH = 1024
  CURRENCY_FORMAT = /\A[A-Z]{3}\z/
  TEST_CODE_FORMAT = /\A[A-Za-z0-9_-]{1,64}\z/

  encrypts :access_token if Chatwoot.encryption_configured?
  self.filter_attributes += [:access_token]

  belongs_to :account
  belongs_to :terms_accepted_by, class_name: 'User', optional: true
  # Instagram inbox whose Unified Login reads the ads (Crm::AdSpend::InstagramLogin).
  belongs_to :ads_channel, class_name: 'Channel::Instagram', optional: true

  before_validation :normalize_fields

  validates :account_id, uniqueness: true
  validates :token_status, inclusion: { in: TOKEN_STATUSES }
  validates :ads_permission, :ads_login_permission, inclusion: { in: ADS_PERMISSIONS }
  validates :last_test_status, inclusion: { in: TEST_STATUSES }, allow_nil: true
  validates :currency, format: { with: CURRENCY_FORMAT, message: ->(*) { error_text(:currency) } }
  validates :access_token, length: { maximum: MAX_TOKEN_LENGTH, message: ->(*) { error_text(:token_too_long) } }
  validates :test_event_code, format: { with: TEST_CODE_FORMAT, message: ->(*) { error_text(:test_code) } }, allow_nil: true
  validate :ready_to_enable, if: -> { enabled? && will_save_change_to_enabled? }

  class << self
    def error_text(key, **)
      I18n.t("meta_capi.errors.#{key}", **)
    end

    # The saved settings of an account, or unsaved defaults.
    def for(account)
      find_or_initialize_by(account_id: account.is_a?(Account) ? account.id : account)
    end
  end

  def token_configured?
    access_token.present?
  end

  # Replaces the token; the new one has to be checked again.
  def token=(value)
    value = value.to_s.strip
    self.access_token = value.presence
    self.token_status = value.present? ? 'unchecked' : 'missing'
    self.token_error = nil
    self.token_checked_at = nil
    self.ads_permission = 'unchecked'
  end

  def terms_accepted?
    terms_version == TERMS_VERSION && terms_accepted_at.present?
  end

  def accept_terms!(user)
    self.terms_version = TERMS_VERSION
    self.terms_accepted_at = Time.current
    self.terms_accepted_by = user
  end

  # True when events can go to Meta: module on (Super Admin), sending on,
  # token saved and not refused, terms of the current version accepted.
  def ready?
    MetaCapi::Gate.module_on?(account) && enabled? && token_configured? &&
      %w[invalid missing_permission].exclude?(token_status) && terms_accepted?
  end

  # True when the pasted token can be used to read the ad spend. Does not depend on
  # the Conversions API: neither its module, its switch nor its permissions.
  def pasted_token_reads_ads?
    token_configured? && token_status != 'invalid' && ads_permission != 'missing'
  end

  # The Instagram login that reads the ads; a pasted token that reads them comes first.
  def ads_login
    ads_channel if ads_channel&.unified_login? && !pasted_token_reads_ads?
  end

  def readable_for_ads?
    return pasted_token_reads_ads? unless ads_login

    ads_login_permission != 'missing' && !ads_login.reauthorization_required?
  end

  # --- What Crm::AdSpend needs from the connection of each platform ---

  def ads_platform
    'meta'
  end

  def ads_credential
    ads_login ? ads_login.access_token : access_token
  end

  def ads_source(_ad_account = nil, **)
    Crm::AdSpend::MetaSource.new(self, **)
  end

  # Why this token or login does not read ads, when the saved check already says so.
  def ads_refusal_reason
    return self.class.error_text(ads_login.reauthorization_required? ? :ads_login_refused : :ads_login_permission_missing) if ads_login

    token_status == 'invalid' ? token_error : self.class.error_text(:ads_permission_missing)
  end

  # Meta refused what reads the ads. A refused login also stops the messages of
  # its inbox, so the inbox is the one that asks for the reconnection.
  def record_ads_refusal(message)
    ads_login ? ads_login.authorization_error! : record_token_check(status: 'invalid', error: message)
  end

  # Test events carry the account's test code (Meta > Events Manager > Test events).
  def test_code_for_sending
    test_mode? ? test_event_code.presence : nil
  end

  def record_token_check(status:, error: nil)
    update!(token_status: status, token_error: error.to_s.truncate(255).presence, token_checked_at: Time.current)
  end

  def record_test(passed:, message:)
    update!(last_test_at: Time.current, last_test_status: passed ? 'ok' : 'failed', last_test_message: message.to_s.truncate(255))
  end

  def serializable_hash(options = nil)
    super.except('access_token')
  end

  private

  def normalize_fields
    self.currency = currency.to_s.strip.upcase
    self.test_event_code = test_event_code.to_s.strip.presence
  end

  def ready_to_enable
    errors.add(:access_token, self.class.error_text(:token_required)) unless token_configured?
    errors.add(:terms_version, self.class.error_text(:terms_required)) unless terms_accepted?
    errors.add(:token_status, self.class.error_text(:token_refused)) if %w[invalid missing_permission].include?(token_status)
  end
end
