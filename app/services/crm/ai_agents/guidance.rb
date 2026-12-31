# What a person tells the AI when giving a conversation back ("Devolver à IA
# com orientação", Atendimento or the conversation): never shown to the
# customer.
#
#   - a private note in the conversation with who wrote it and the text;
#   - the AI answers the customer right away following it
#     (Crm::AiAgents::GuidedReply), unless answer: false (a case answer, whose
#     message the case flow already sends, Crm::SupportCases::CustomerMessage);
#   - the later answers of the AI in the conversation still read the last ones
#     (Crm::AiAgents::Prompt, "Guidance from your team");
#   - when the conversation is resolved, the Curador, when on, learns from it too
#     (Crm::Ai::ResolveLearning), keeping what holds for every customer.
class Crm::AiAgents::Guidance
  NOTE_SOURCE_PREFIX = 'crm-ai-guidance-'.freeze
  ATTRIBUTE = 'crm_ai_guidance'.freeze
  MAX_TEXT = 2_000
  # Fewest characters from the screen ("Devolver e continuar"): an "ok" tells the AI nothing.
  MIN_TEXT = 5
  # How many of the last ones the AI still reads in the conversation.
  RECENT = 5

  Result = Struct.new(:note, keyword_init: true)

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

  def initialize(conversation:, user:, text:)
    @conversation = conversation
    @user = user
    @text = text.to_s.strip
  end

  def perform(answer: true)
    note = create_note
    Crm::AiAgents::GuidanceJob.perform_later(note.id) if answer
    Result.new(note: note)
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
end
