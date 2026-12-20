# What a person tells the AI when giving a conversation back ("Devolver à IA
# com orientação", Central de alertas or the conversation): never shown to the
# customer.
#
#   - a private note in the conversation with who wrote it and the text;
#   - the AI answers the customer right away following it
#     (Crm::AiAgents::GuidedReply), unless answer: false (a case answer, whose
#     message the case flow already sends, Crm::SupportCases::CustomerMessage);
#   - the later answers of the AI in the conversation still read the last ones
#     (Crm::AiAgents::Prompt, "Guidance from your team");
#   - save_to_knowledge: also a knowledge suggestion for an administrator to
#     approve (CrmKnowledgeSuggestion, "Aprender com as conversas"), so the AI
#     does not need to ask again. It is not a knowledge item straight away: the
#     text was written for one customer and may hold their details.
class Crm::AiAgents::Guidance
  NOTE_SOURCE_PREFIX = 'crm-ai-guidance-'.freeze
  ATTRIBUTE = 'crm_ai_guidance'.freeze
  MAX_TEXT = 2_000
  # Fewest characters from the screen ("Devolver e continuar"): an "ok" tells the AI nothing.
  MIN_TEXT = 5
  # How many of the last ones the AI still reads in the conversation.
  RECENT = 5
  TITLE_CHARS = 100

  Result = Struct.new(:note, :knowledge, keyword_init: true)

  # The texts of the last guidance notes of the conversation, oldest first.
  def self.texts(conversation)
    notes(conversation).reorder(id: :desc).limit(RECENT).to_a.reverse.filter_map do |note|
      note.additional_attributes.to_h[ATTRIBUTE].to_s.strip.presence
    end
  end

  def self.notes(conversation)
    conversation.messages.where(private: true).where('messages.source_id LIKE ?', "#{NOTE_SOURCE_PREFIX}%")
  end

  # nil when the text fits, else the error code. minimum: MIN_TEXT from the screen;
  # the API keeps any text that is not blank.
  def self.problem(text, minimum: 1)
    length = text.to_s.strip.length
    return 'guidance_blank' if length.zero?
    return 'guidance_short' if length < minimum

    'guidance_long' if length > MAX_TEXT
  end

  def initialize(conversation:, user:, text:, save_to_knowledge: false)
    @conversation = conversation
    @user = user
    @text = text.to_s.strip
    @save_to_knowledge = ActiveModel::Type::Boolean.new.cast(save_to_knowledge)
  end

  def perform(answer: true)
    note = create_note
    knowledge = suggest_knowledge if @save_to_knowledge
    Crm::AiAgents::GuidanceJob.perform_later(note.id) if answer
    Result.new(note: note, knowledge: knowledge)
  end

  private

  def create_note
    content = Crm::AiAgents.in_account_language(@conversation.account) do
      I18n.t('crm_ai_agents.guidance.note', name: @user.name.to_s.presence || '-', text: @text)
    end
    @conversation.messages.create!(account_id: @conversation.account_id, inbox_id: @conversation.inbox_id, message_type: :outgoing,
                                   private: true, sender: @user, content: content,
                                   source_id: "#{NOTE_SOURCE_PREFIX}#{SecureRandom.hex(8)}",
                                   additional_attributes: { ATTRIBUTE => @text })
  end

  # 'suggested' or why it was not: the queue of suggestions is full.
  def suggest_knowledge
    return 'queue_full' if CrmKnowledgeSuggestion.queue_full?(@conversation.account)

    CrmKnowledgeSuggestion.create!(account_id: @conversation.account_id, kind: 'knowledge', title: title,
                                   content: @text.first(CrmKnowledgeItem::MAX_CONTENT), source_conversation: @conversation,
                                   contact: nil)
    'suggested'
  end

  def title
    first_line = @text.lines.first.to_s.squish
    Crm::AiAgents.in_account_language(@conversation.account) do
      I18n.t('crm_ai_agents.guidance.knowledge_title', text: first_line.truncate(TITLE_CHARS))
    end.first(CrmKnowledgeItem::MAX_TITLE)
  end
end
