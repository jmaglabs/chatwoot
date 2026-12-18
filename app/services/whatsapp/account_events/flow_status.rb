# flows: a WhatsApp Flow was created, published, limited, blocked or deprecated. Updates the status
# of the copy of this inbox at once; a Flow it does not know yet is copied from Meta by a job.
# The other events of this field (error rate, latency...) are about Flows that use an own server,
# which Chatwoot does not create, so they are ignored.
# https://developers.facebook.com/docs/whatsapp/flows/reference/flowswebhooks
class Whatsapp::AccountEvents::FlowStatus < Whatsapp::AccountEvents::BaseHandler
  EVENT = 'FLOW_STATUS_CHANGE'.freeze
  NOTICES = { 'BLOCKED' => 'flow_blocked', 'THROTTLED' => 'flow_throttled', 'DEPRECATED' => 'flow_deprecated' }.freeze
  LIMITED_STATUSES = %w[BLOCKED THROTTLED].freeze
  MODULE_NAME = 'whatsapp_flows'.freeze
  # A Flow created on the Flow screen is saved by that request; the job only copies what is still missing.
  COPY_DELAY = 1.minute

  def perform
    return unless status_change? && AccountModules.enabled?(channel.account, MODULE_NAME)
    return if flow&.removed? || !record

    flow ? save_status : copy_flow
  end

  private

  def status_change?
    value[:event] == EVENT && flow_id.present? && WhatsappFlow::STATUSES.include?(status)
  end

  def save_status
    flow.update_columns(status: status, updated_at: Time.current) if flow.status != status # rubocop:disable Rails/SkipsModelValidations
  end

  def copy_flow
    Whatsapp::Flows::CopyJob.set(wait: COPY_DELAY).perform_later(channel.inbox, flow_id)
  end

  def flow_id
    @flow_id ||= code(value[:flow_id])
  end

  def status
    @status ||= code(value[:new_status])
  end

  def flow
    @flow ||= WhatsappFlow.find_by(inbox_id: channel.inbox.id, flow_id: flow_id)
  end

  # Publishing is only news when Meta had limited or blocked the Flow. Who deprecated it on the Flow
  # screen already knows, so that one is not e-mailed.
  def record
    notifier.record(subject: "flow:#{flow_id}:status", kind: kind, state: status, active: kind != 'flow_status',
                    email: !(status == 'DEPRECATED' && flow&.status == 'DEPRECATED'), data: { name: name })
  end

  def kind
    return 'flow_released' if status == 'PUBLISHED' && LIMITED_STATUSES.include?(value[:old_status])

    NOTICES.fetch(status, 'flow_status')
  end

  # Another inbox of the same account can have the copy that this one does not.
  def name
    (flow || WhatsappFlow.find_by(account_id: channel.account_id, flow_id: flow_id))&.name.to_s.truncate(120).presence || flow_id
  end
end
