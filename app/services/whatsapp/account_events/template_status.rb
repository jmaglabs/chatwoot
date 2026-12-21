# message_template_status_update: approved, rejected, paused, disabled...
class Whatsapp::AccountEvents::TemplateStatus < Whatsapp::AccountEvents::TemplateHandler
  APPROVED_EVENTS = %w[APPROVED REINSTATED UNARCHIVED].freeze
  # Warnings only: the template can still be sent, so its stored status stays.
  UNCHANGED_EVENTS = %w[FLAGGED LOCKED].freeze
  NOTICES = { 'REJECTED' => 'template_rejected', 'PAUSED' => 'template_paused', 'DISABLED' => 'template_disabled',
              'FLAGGED' => 'template_flagged' }.freeze

  def perform
    return if event.nil? || template_id.blank? || !record

    known = update_stored_template { |template| changed_template(template) }
    # The approved text can differ from the stored one, and a new template is not stored yet.
    sync_templates if APPROVED_EVENTS.include?(event) || (!known && event != 'DELETED')
  end

  private

  def event
    @event ||= code(value[:event])
  end

  def record
    kind = NOTICES[event]
    notifier.record(subject: subject(:status), kind: kind || 'template_status', state: event, active: kind.present?,
                    data: template_data.merge(reason: code(value[:reason])))
  end

  def changed_template(template)
    return if event == 'DELETED'
    return template if UNCHANGED_EVENTS.include?(event)

    changed = template.except('rejected_reason').merge('status' => APPROVED_EVENTS.include?(event) ? 'APPROVED' : event)
    # Shown on the templates screen (JMAG Labs fork); the sync keeps it while the template stays rejected.
    changed['rejected_reason'] = rejected_reason if event == 'REJECTED' && rejected_reason
    changed
  end

  def rejected_reason
    reason = code(value[:reason])
    reason unless reason.nil? || reason == 'NONE'
  end
end
