# == Schema Information
#
# Table name: inbox_capacity_limits
#
#  id                       :bigint           not null, primary key
#  conversation_limit       :integer          not null
#  created_at               :datetime         not null
#  updated_at               :datetime         not null
#  agent_capacity_policy_id :bigint           not null
#  inbox_id                 :bigint           not null
#
# Indexes
#
#  idx_on_agent_capacity_policy_id_inbox_id_71c7ec4caf      (agent_capacity_policy_id,inbox_id) UNIQUE
#  index_inbox_capacity_limits_on_agent_capacity_policy_id  (agent_capacity_policy_id)
#  index_inbox_capacity_limits_on_inbox_id                  (inbox_id)
#
class InboxCapacityLimit < ApplicationRecord
  belongs_to :agent_capacity_policy
  belongs_to :inbox

  validates :conversation_limit, numericality: { only_integer: true, greater_than: 0, less_than_or_equal_to: (2**31) - 1 }
  validates :inbox_id, uniqueness: { scope: :agent_capacity_policy_id, message: ->(*) { I18n.t('agent_capacity_policy.inbox_already_assigned') } }
  validate :inbox_from_same_account

  private

  def inbox_from_same_account
    return if inbox.blank? || agent_capacity_policy.blank?
    return if inbox.account_id == agent_capacity_policy.account_id

    errors.add(:inbox_id, :invalid)
  end
end
