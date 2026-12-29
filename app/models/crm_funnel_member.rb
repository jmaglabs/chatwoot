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
class CrmFunnelMember < ApplicationRecord
  logs_activity on: %i[create destroy], refs: -> { { funnel_id: funnel_id, user_id: user_id } }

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
