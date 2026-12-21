# == Schema Information
#
# Table name: crm_funnel_members
#
#  id         :bigint           not null, primary key
#  created_at :datetime         not null
#  updated_at :datetime         not null
#  account_id :bigint           not null
#  funnel_id  :bigint           not null
#  user_id    :bigint           not null
#
# Indexes
#
#  index_crm_funnel_members_on_account_id             (account_id)
#  index_crm_funnel_members_on_funnel_id_and_user_id  (funnel_id,user_id) UNIQUE
#  index_crm_funnel_members_on_user_id                (user_id)
#
# Foreign Keys
#
#  fk_rails_...  (account_id => accounts.id) ON DELETE => cascade
#  fk_rails_...  (funnel_id => crm_funnels.id) ON DELETE => cascade
#  fk_rails_...  (user_id => users.id) ON DELETE => cascade
#
class CrmFunnelMember < ApplicationRecord
  belongs_to :account
  belongs_to :funnel, class_name: 'CrmFunnel', inverse_of: :funnel_members
  belongs_to :user

  validates :user_id, uniqueness: { scope: :funnel_id }
  validate :user_belongs_to_account

  before_validation { self.account_id ||= funnel&.account_id }

  private

  def user_belongs_to_account
    return if user.blank? || account.blank?
    return if account.account_users.exists?(user_id: user_id)

    errors.add(:user, I18n.t('crm_funnels.errors.member_not_in_account'))
  end
end
