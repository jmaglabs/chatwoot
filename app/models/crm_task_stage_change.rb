# == Schema Information
#
# Table name: crm_task_stage_changes
#
#  id            :bigint           not null, primary key
#  changed_at    :datetime         not null
#  account_id    :bigint           not null
#  from_stage_id :bigint
#  funnel_id     :bigint           not null
#  task_id       :bigint           not null
#  to_stage_id   :bigint           not null
#  user_id       :bigint
#
class CrmTaskStageChange < ApplicationRecord
  belongs_to :account
  belongs_to :funnel, class_name: 'CrmFunnel', inverse_of: :task_stage_changes
  belongs_to :task, class_name: 'CrmTask', inverse_of: :stage_changes
  belongs_to :from_stage, class_name: 'CrmFunnelStage', optional: true
  belongs_to :to_stage, class_name: 'CrmFunnelStage'
  belongs_to :user, optional: true

  def push_event_data
    {
      id: id,
      from_stage: from_stage&.push_event_data,
      to_stage: to_stage&.push_event_data,
      user: user && { id: user.id, name: user.available_name },
      changed_at: changed_at&.iso8601
    }
  end
end
