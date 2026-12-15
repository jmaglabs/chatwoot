class SupportTriage::MessageJob < ApplicationJob
  queue_as :default

  def perform(message_id)
    message = Message.find_by(id: message_id)
    return unless message && SupportTriage::Pilot.accepts_message?(message)

    conversation = message.conversation
    return unless SupportTriage::Pilot.bot_for(conversation)

    source_id = "crm-triage-message-#{message.id}"
    return if conversation.messages.exists?(source_id: source_id)

    answer = SupportTriage::FaqAnswer.new(message).perform
    deliver_answer(message, conversation, answer, source_id)
  end

  private

  def deliver_answer(message, conversation, answer, source_id)
    conversation.with_lock do
      bot = SupportTriage::Pilot.bot_for(conversation)
      next unless bot
      next if conversation.messages.exists?(source_id: source_id)

      answer ||= open_case(message, conversation)
      SupportTriage::Pilot.deliver(conversation, bot, answer, source_id)
    end
  end

  def open_case(message, conversation)
    existing = SupportCase.open.where(conversation: conversation).where.not(source_message_id: nil)
    I18n.with_locale(conversation.account.locale) do
      unless existing.exists?
        SupportCase.create!(conversation: conversation, source_message: message,
                            title: I18n.t('crm_triage.case_title'), details: message.content.truncate(4000))
      end

      I18n.t('crm_triage.human_review')
    end
  end
end
