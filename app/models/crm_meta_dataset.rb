# == Schema Information
#
# Table name: crm_meta_datasets
#
#  id         :bigint           not null, primary key
#  enabled    :boolean          default(TRUE), not null
#  linked_at  :datetime
#  created_at :datetime         not null
#  updated_at :datetime         not null
#  account_id :bigint           not null
#  dataset_id :string(32)
#  inbox_id   :bigint           not null
#  page_id    :string(32)
#
# Indexes
#
#  index_crm_meta_datasets_on_account_id  (account_id)
#  index_crm_meta_datasets_on_inbox_id    (inbox_id) UNIQUE
#
# Foreign Keys
#
#  fk_rails_...  (account_id => accounts.id) ON DELETE => cascade
#  fk_rails_...  (inbox_id => inboxes.id) ON DELETE => cascade
#

# The Meta dataset that receives the conversion events of one WhatsApp inbox.
# The WhatsApp Business Account (WABA) is read from the inbox every time, so a
# reconnected number never sends with an old WABA.
#
# Phase 1 supports only WhatsApp Cloud API inboxes: Meta documents
# business_messaging events with the WABA of the Cloud API. WAHA (unofficial)
# and 360dialog inboxes are listed with the reason they cannot send.
class CrmMetaDataset < ApplicationRecord
  META_ID_FORMAT = /\A\d{5,32}\z/

  belongs_to :account
  belongs_to :inbox

  before_validation :normalize_ids

  validates :inbox_id, uniqueness: true
  validates :dataset_id, format: { with: META_ID_FORMAT, message: ->(*) { CrmMetaConnection.error_text(:dataset_id) } },
                         allow_nil: true
  validates :page_id, format: { with: META_ID_FORMAT, message: ->(*) { CrmMetaConnection.error_text(:page_id) } }, allow_nil: true
  validate :inbox_of_account

  class << self
    # Why an inbox cannot send conversion events, or nil when it can.
    def unsupported_reason(inbox)
      channel = inbox&.channel
      return 'not_whatsapp' unless channel.is_a?(Channel::Whatsapp)
      return 'waha_unsupported' if channel.provider == 'waha'
      return 'provider_unsupported' unless channel.provider == 'whatsapp_cloud'
      return 'no_waba' if waba_id_for(inbox).blank?

      nil
    end

    def waba_id_for(inbox)
      channel = inbox&.channel
      return unless channel.is_a?(Channel::Whatsapp)

      # messaging_account_id is the WABA confirmed by an inbound webhook (WhatsappMessagingAccount).
      config = channel.provider_config || {}
      (config['messaging_account_id'].presence || config['business_account_id'].presence)&.to_s
    end
  end

  def waba_id
    self.class.waba_id_for(inbox)
  end

  def unsupported_reason
    self.class.unsupported_reason(inbox)
  end

  # Ready to receive events: sending on for the inbox, dataset known, inbox supported.
  def usable?
    enabled? && dataset_id.present? && unsupported_reason.nil?
  end

  private

  def normalize_ids
    self.dataset_id = dataset_id.to_s.strip.presence
    self.page_id = page_id.to_s.strip.presence
  end

  def inbox_of_account
    errors.add(:inbox, CrmMetaConnection.error_text(:inbox)) if inbox && inbox.account_id != account_id
  end
end
