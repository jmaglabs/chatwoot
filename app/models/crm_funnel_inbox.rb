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
# Indexes
#
#  index_crm_funnel_inboxes_on_account_id              (account_id)
#  index_crm_funnel_inboxes_on_funnel_id_and_inbox_id  (funnel_id,inbox_id) UNIQUE
#  index_crm_funnel_inboxes_on_inbox_id                (inbox_id)
#
# Foreign Keys
#
#  fk_rails_...  (account_id => accounts.id) ON DELETE => cascade
#  fk_rails_...  (funnel_id => crm_funnels.id) ON DELETE => cascade
#  fk_rails_...  (inbox_id => inboxes.id) ON DELETE => cascade
#
class CrmFunnelInbox < ApplicationRecord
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
