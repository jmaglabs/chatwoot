# == Schema Information
#
# Table name: crm_funnel_inboxes
#
#  id         :bigint           not null, primary key
#  created_at :datetime         not null
#  updated_at :datetime         not null
#  account_id :bigint           not null
#  funnel_id  :bigint           not null
#  inbox_id   :bigint           not null
#
class CrmFunnelInbox < ApplicationRecord
  logs_activity on: %i[create destroy], refs: -> { { funnel_id: funnel_id, inbox_id: inbox_id } }

  belongs_to :account
  belongs_to :funnel, class_name: 'CrmFunnel', inverse_of: :funnel_inboxes
  belongs_to :inbox

  validates :inbox_id, uniqueness: { scope: :funnel_id }
  validate :inbox_belongs_to_account

  before_validation { self.account_id ||= funnel&.account_id }

  private

  def inbox_belongs_to_account
    return if inbox.blank? || inbox.account_id == account_id

    errors.add(:inbox, I18n.t('crm_funnels.errors.inbox_not_in_account'))
  end
end
