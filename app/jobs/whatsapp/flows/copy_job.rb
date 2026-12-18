# Copies from Meta a Flow that a webhook named and the inbox does not have yet. A Flow deleted on the
# Flow screen of another inbox of the account stays deleted.
class Whatsapp::Flows::CopyJob < ApplicationJob
  queue_as :low

  def perform(inbox, meta_flow_id)
    return if inbox.channel.try(:provider) != 'whatsapp_cloud'

    copies = WhatsappFlow.where(account_id: inbox.account_id, flow_id: meta_flow_id)
    return if copies.removed.or(copies.where(inbox_id: inbox.id)).exists?

    Whatsapp::Flows::SyncService.new(inbox).refresh(meta_flow_id)
  rescue Whatsapp::Flows::ApiClient::Error, ActiveRecord::RecordNotUnique => e
    # The "sync" button of the Flow screen copies it later.
    Rails.logger.info("[WHATSAPP_FLOWS] copy skipped flow=#{meta_flow_id}: #{e.class}")
  end
end
