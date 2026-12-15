class SupportTriage::ReplyJob < ApplicationJob
  queue_as :default

  def perform(case_id)
    item = SupportCase.resolved.find_by(id: case_id)
    return unless item&.source_message_id?

    conversation = item.conversation
    source_id = "crm-triage-case-#{item.id}"
    conversation.with_lock do
      bot = SupportTriage::Pilot.bot_for(conversation)
      next unless bot
      next if conversation.messages.exists?(source_id: source_id)

      SupportTriage::Pilot.deliver(conversation, bot, item.resolution, source_id)
    end
  end
end
