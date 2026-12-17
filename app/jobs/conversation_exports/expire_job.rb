# Apaga o PDF das exportações de conversa vencidas (ConversationExport::RETENTION)
# e marca como expiradas. O registro fica no histórico e na auditoria.
class ConversationExports::ExpireJob < ApplicationJob
  queue_as :scheduled_jobs

  def perform
    ConversationExport.due_for_expiry.find_each do |export|
      export.expire!
    rescue StandardError => e
      Rails.logger.error("Conversation export #{export.id} expiry failed: #{e.class}: #{e.message}")
    end
  end
end
