# Copies the Flows of the inbox WABA from Meta: name, status, categories and,
# from each Flow JSON, the screens, field labels and option titles used to show
# the answers. Flows Meta no longer lists are removed; the administrator
# settings (contact_mapping) of the others are kept.
class Whatsapp::Flows::SyncService
  def initialize(inbox)
    @inbox = inbox
    @channel = inbox.channel
    @client = Whatsapp::Flows::ApiClient.new(@channel)
  end

  def perform
    now = Time.current
    remote = @client.list_flows
    seen = remote.filter_map { |data| save_flow(data, now)&.flow_id }
    WhatsappFlow.where(inbox_id: @inbox.id).where.not(flow_id: seen).destroy_all
    WhatsappFlow.where(inbox_id: @inbox.id).ordered
  end

  private

  def save_flow(data, now)
    return if data['id'].blank?

    flow = WhatsappFlow.find_or_initialize_by(inbox_id: @inbox.id, flow_id: data['id'].to_s)
    flow.assign_attributes(
      account_id: @inbox.account_id,
      name: data['name'].presence || data['id'].to_s,
      status: WhatsappFlow::STATUSES.include?(data['status']) ? data['status'] : 'DRAFT',
      categories: Array(data['categories']),
      json_version: data['json_version'],
      validation_errors: Array(data['validation_errors']).map { |error| error.slice('error', 'error_type', 'message') },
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
