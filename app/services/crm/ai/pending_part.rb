# The part of a reading of a period (Crm::Ai::SelfLearningPeriod) that finds what is
# left to do in the conversation: the same work of Crm::Ai::PendingAnalysis (same
# rules, same row, Atendimento > Pendências) in the call that learns and rates, so
# the conversation is paid once.
#
# Only for a conversation queued for this run (Crm::Ai::ReadingPlan) and when the AI that
# reads it is the one chosen for this work. The others stay queued, and
# Crm::Ai::PendingAnalysisRun.take_over! reads them apart when the reading ends.
#
#   part = Crm::Ai::PendingPart.for(run, conversation)  # => nil, or the part
#   part.transcript                                      # with dates and attachments
#   part.keep(result)                                    # after an answer
class Crm::Ai::PendingPart
  # Room for this part in the answer, besides the one of the others.
  MAX_TOKENS = Crm::Ai::PendingAnalysis::MAX_TOKENS
  SPEAKERS = { 'User' => 'Human agent', 'AgentBot' => 'AI agent' }.freeze

  # agent: the AI agent the call is made with, when it is not the one of the conversation.
  def self.for(run, conversation, agent: nil)
    asked = run&.details.to_h['pending']
    return if asked.blank? || !CrmAiConversationAnalysis.exists?(conversation_id: conversation.id, queued_run_id: run.id)

    provider = Crm::Ai::AccountProvider.resolve(conversation.account, agent: agent, conversation: conversation)
    new(run, conversation, provider) if asked['provider'] == provider.provider && asked['model'] == provider.model
  end

  attr_reader :analysis

  def initialize(run, conversation, provider)
    @run = run
    @conversation = conversation
    @analysis = Crm::Ai::PendingAnalysis.new(conversation, provider: provider, user: User.find_by(id: run.details['user_id']))
  end

  # What the parts read, in one text: the last messages with their dates and
  # attachments (as this work reads them) and the last ones with text (as learning
  # reads them), each up to the longest of the two.
  def transcript
    @analysis.prompt(messages, chars: Crm::Ai::SelfLearning::MESSAGE_CHARS) do |message|
      message.incoming? ? 'Customer' : SPEAKERS.fetch(message.sender_type, 'Agent')
    end
  end

  # An answer without this part fails only this part. Without an answer, the
  # conversation stays queued.
  def keep(result)
    return unless result.ok?

    kept = @analysis.keep(result.content, messages.last.id)
    @run.add_detail(kept ? :pending_analysed : :pending_failed)
  end

  private

  def messages
    @messages ||= (@analysis.history + with_text).uniq.sort_by(&:id)
  end

  def with_text
    @conversation.messages.where(private: false, message_type: %i[incoming outgoing]).where.not(content: [nil, ''])
                 .reorder(id: :desc).limit(Crm::Ai::SelfLearning::HISTORY_LIMIT).includes(:attachments).to_a
  end
end
