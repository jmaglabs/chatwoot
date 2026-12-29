# == Schema Information
#
# Table name: crm_google_connections
#
#  id               :bigint           not null, primary key
#  connected_at     :datetime
#  refresh_token    :text
#  token_checked_at :datetime
#  token_error      :string(255)
#  token_status     :string(30)       default("missing"), not null
#  created_at       :datetime         not null
#  updated_at       :datetime         not null
#  account_id       :bigint           not null
#  connected_by_id  :bigint
#
# Indexes
#
#  index_crm_google_connections_on_account_id  (account_id) UNIQUE
#
# Foreign Keys
#
#  fk_rails_...  (account_id => accounts.id) ON DELETE => cascade
#  fk_rails_...  (connected_by_id => users.id) ON DELETE => nullify
#

# Google Ads login of one account, only to read the cost of its ads
# (Crm::AdSpend). Google has no read-only permission for Google Ads, so the
# code is what keeps it so: GoogleClient has no call that changes anything.
# The refresh token is encrypted and never leaves the server; the short-lived
# access tokens made from it are not saved.
class CrmGoogleConnection < ApplicationRecord
  logs_activity only: %i[connected_at]

  TOKEN_STATUSES = %w[missing ok invalid].freeze

  encrypts :refresh_token if Chatwoot.encryption_configured?
  self.filter_attributes += [:refresh_token]

  belongs_to :account
  belongs_to :connected_by, class_name: 'User', optional: true

  validates :account_id, uniqueness: true
  validates :token_status, inclusion: { in: TOKEN_STATUSES }

  class << self
    def error_text(key, **)
      I18n.t("google_ads.errors.#{key}", **)
    end

    # The saved connection of an account, or an unsaved empty one.
    def for(account)
      find_or_initialize_by(account_id: account.is_a?(Account) ? account.id : account)
    end
  end

  def connect!(refresh_token, user)
    update!(refresh_token: refresh_token, connected_by: user, connected_at: Time.current,
            token_status: 'ok', token_error: nil, token_checked_at: Time.current)
  end

  # Only forgets the token here. Asking Google to revoke it would also cut the
  # Gmail inboxes that the same person connected with the same Google app.
  def disconnect!
    update!(refresh_token: nil, connected_by: nil, connected_at: nil, token_status: 'missing', token_error: nil, token_checked_at: nil)
  end

  def token_configured?
    refresh_token.present?
  end

  def readable_for_ads?
    token_configured? && token_status != 'invalid'
  end

  def record_token_check(status:, error: nil)
    update!(token_status: status, token_error: error.to_s.truncate(255).presence, token_checked_at: Time.current)
  end

  # --- What Crm::AdSpend needs from the connection of each platform ---

  def ads_platform
    'google'
  end

  def ads_credential
    refresh_token
  end

  def ads_source(ad_account = nil, **)
    Crm::AdSpend::GoogleSource.new(self, login_id: ad_account&.login_external_id, **)
  end

  def ads_refusal_reason
    token_error
  end

  def record_ads_refusal(message)
    record_token_check(status: 'invalid', error: message)
  end

  def serializable_hash(options = nil)
    super.except('refresh_token')
  end
end
