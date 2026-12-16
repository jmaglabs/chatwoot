# Dispatches the crm.task_* events after the surrounding transaction commits, so
# realtime, webhooks and funnel automations see every change, whatever made it
# (API, conversation sidebar or an automation).
module CrmTaskEvents
  extend ActiveSupport::Concern

  included do
    after_create_commit :dispatch_crm_task_created
    after_update_commit :dispatch_crm_task_updated
    after_destroy_commit :dispatch_crm_task_deleted
  end

  private

  def dispatch_crm_task_created
    dispatch_crm_event(Events::Types::CRM_TASK_CREATED, crm_event_data(changed_attributes: saved_changes.keys))
  end

  def dispatch_crm_task_updated
    changed = saved_changes.keys - %w[updated_at]
    return if changed.empty?

    data = crm_event_data(changed_attributes: changed)
    dispatch_crm_event(Events::Types::CRM_TASK_UPDATED, data)
    return unless changed.include?('stage_id')

    previous_stage = CrmFunnelStage.find_by(id: saved_changes['stage_id'].first)
    dispatch_crm_event(Events::Types::CRM_TASK_STAGE_CHANGED, data.merge(previous_stage: previous_stage&.push_event_data))
  end

  def dispatch_crm_task_deleted
    dispatch_crm_event(
      Events::Types::CRM_TASK_DELETED,
      account: account, funnel_id: funnel_id,
      task_data: { id: id, funnel_id: funnel_id, stage_id: stage_id },
      performed_by: Current.executed_by
    )
  end

  def crm_event_data(changed_attributes:)
    { task: self, account: account, changed_attributes: changed_attributes, performed_by: Current.executed_by }
  end

  def dispatch_crm_event(name, data)
    Rails.configuration.dispatcher.dispatch(name, Time.zone.now, data)
  end
end
