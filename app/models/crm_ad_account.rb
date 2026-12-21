# An ad account (Meta or Google) an administrator chose for the ads report,
# and how far its spend was read:
#   synced_through       last day covered by the latest complete reading
#   history_start        first day of the initial import (90 days back)
#   history_loaded_from  oldest day already imported
#   access_alerted_at    the administrators know the access is lost; empty again
#                        after a reading that worked
#   login_external_id    Google only: the manager account used to reach it
# Turning it off stops the reading and keeps the numbers.
# == Schema Information
#
# Table name: crm_ad_accounts
#
#  id                  :bigint           not null, primary key
#  access_alerted_at   :datetime
#  currency            :string(3)
#  enabled             :boolean          default(FALSE), not null
#  history_loaded_from :date
#  history_start       :date
#  last_synced_at      :datetime
#  name                :string(255)
#  platform            :string(20)       not null
#  retry_at            :datetime
#  sync_error          :string(255)
#  sync_status         :string(20)       default("pending"), not null
#  synced_through      :date
#  time_zone           :string(64)
#  created_at          :datetime         not null
#  updated_at          :datetime         not null
#  account_id          :bigint           not null
#  external_id         :string(64)       not null
#  login_external_id   :string(64)
#
# Indexes
#
#  index_crm_ad_accounts_on_account_platform_external  (account_id,platform,external_id) UNIQUE
#
# Foreign Keys
#
#  fk_rails_...  (account_id => accounts.id) ON DELETE => cascade
#
class CrmAdAccount < ApplicationRecord
  CONNECTIONS = { 'meta' => 'CrmMetaConnection', 'google' => 'CrmGoogleConnection' }.freeze
  PLATFORMS = CONNECTIONS.keys.freeze
  # pending: not read yet; waiting: the platform asked to slow down (retry_at);
  # access_lost: token refused or no access to the ad account; error: no answer.
  SYNC_STATUSES = %w[pending ok waiting access_lost error].freeze

  belongs_to :account
  has_many :spends, class_name: 'CrmAdSpend', foreign_key: :ad_account_id, dependent: :delete_all, inverse_of: :ad_account

  validates :platform, inclusion: { in: PLATFORMS }
  validates :sync_status, inclusion: { in: SYNC_STATUSES }
  validates :external_id, presence: true, format: { with: /\A\d{1,64}\z/ }, uniqueness: { scope: [:account_id, :platform] }

  scope :enabled, -> { where(enabled: true) }
  scope :on_platform, ->(platform) { where(platform: platform) }

  # The token of the account for the platform of this ad account.
  def connection
    CONNECTIONS.fetch(platform).constantize.for(account_id)
  end

  # The platform reports each day in the time zone of the ad account.
  def zone
    ActiveSupport::TimeZone[time_zone.to_s] || ActiveSupport::TimeZone['UTC']
  end

  def history_loaded?
    history_start.present? && history_loaded_from.present? && history_loaded_from <= history_start
  end

  def waiting?
    retry_at.present? && retry_at.future?
  end

  # Nothing leaves the server while this is false.
  def readable?
    enabled? && AccountModules.enabled?(account, 'crm_ads') && !waiting?
  end

  def record_sync(status, error: nil, retry_at: nil)
    update!(sync_status: status, sync_error: error.to_s.truncate(255).presence, retry_at: retry_at)
  end
end
