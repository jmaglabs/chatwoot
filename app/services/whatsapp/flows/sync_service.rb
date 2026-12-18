# Copies the Flows of the inbox WABA from Meta: name, status, categories and,
# from each Flow JSON, the screens, field labels and option titles used to show
# the answers. Flows Meta no longer lists are removed; the administrator
# settings (contact_mapping) of the others are kept. Flows deleted in Chatwoot
# that Meta still lists (removed_at) stay hidden as they are.
class Whatsapp::Flows::SyncService
  ERROR_KEYS = %w[error error_type message line_start line_end column_start column_end].freeze
  POINTER_KEYS = %w[line_start line_end column_start column_end path].freeze

  def initialize(inbox)
    @inbox = inbox
    @channel = inbox.channel
    @client = Whatsapp::Flows::ApiClient.new(@channel)
  end

  def perform
    now = Time.current
    remote = @client.list_flows
    hidden = inbox_flows.removed
    hidden_ids = hidden.pluck(:flow_id)
    seen = remote.reject { |data| hidden_ids.include?(data['id'].to_s) }.filter_map { |data| save_flow(data, now)&.flow_id }
    inbox_flows.visible.where.not(flow_id: seen).destroy_all
    hidden.update_all(synced_at: now) # rubocop:disable Rails/SkipsModelValidations
    inbox_flows.visible.ordered
  end

  # Copies one Flow again, after an action done from Chatwoot (create,
  # upload, publish, deprecate).
  def refresh(meta_flow_id)
    save_flow(@client.flow(meta_flow_id), Time.current)
  end

  # Meta validation error with the place in the Flow JSON (lines and columns
  # start at 1) and the path of each pointer.
  def self.validation_errors(errors)
    Array(errors).first(100).filter_map do |error|
      next unless error.is_a?(Hash)

      pointers = Array(error['pointers']).first(20).filter_map { |pointer| pointer.slice(*POINTER_KEYS) if pointer.is_a?(Hash) }
      pointers.any? ? error.slice(*ERROR_KEYS).merge('pointers' => pointers) : error.slice(*ERROR_KEYS)
    end
  end

  private

  def inbox_flows
    WhatsappFlow.where(inbox_id: @inbox.id)
  end

  def save_flow(data, now)
    return if data['id'].blank?

    flow = WhatsappFlow.find_or_initialize_by(inbox_id: @inbox.id, flow_id: data['id'].to_s)
    flow.assign_attributes(
      account_id: @inbox.account_id,
      name: data['name'].presence || data['id'].to_s,
      status: WhatsappFlow::STATUSES.include?(data['status']) ? data['status'] : 'DRAFT',
      categories: Array(data['categories']),
      json_version: data['json_version'],
      validation_errors: self.class.validation_errors(data['validation_errors']),
      synced_at: now
    )
    assign_flow_json(flow)
    flow.save!(validate: false)
    flow
  end

  def assign_flow_json(flow)
    json = @client.flow_json(flow.flow_id)
    return if json.blank?

    details = Whatsapp::Flows::FlowJsonParser.new(json).perform
    flow.assign_attributes(details)
  rescue Whatsapp::Flows::ApiClient::Error => e
    Rails.logger.info("[WHATSAPP_FLOWS] flow json skipped flow=#{flow.flow_id}: #{e.message}")
  end
end
