# When a conversation is resolved, the AI checks if something was left to do in it
# (Crm::Ai::PendingAnalysis), and Atendimento > Pendências lists it when so.
#   resolved!  the reading made while people were still answering no longer counts, and
#              a new one is asked for WAIT later (a conversation reopened meanwhile is not read);
#   perform    reads it, once for each time it is resolved. Not when: it is open again;
#              it is a group, a phone call or an email (as in Pendências); the customer
#              never wrote; it was read after it was resolved, or waits for a run
#              (Crm::Ai::PendingAnalysisRun); a person marked it as done and nobody wrote
#              since; the AI is off or not set up.
# At most DAILY_LIMIT an account in 24 hours, with the single ones an administrator asks
# for: resolving hundreds at once must not become a bill nobody expected. What is left out
# is still found by "Analisar período".
#
# The same moment is when the Curador learns, with "A cada conversa resolvida"
# (Crm::Ai::ResolveLearning): one call does both when the AI chosen for this work is
# the main one of the account, which reads for the Curador.
class Crm::Ai::PendingAfterClose
  WAIT = 3.minutes
  DAILY_LIMIT = 200

  def self.resolved!(conversation, resolved_at)
    CrmAiConversationAnalysis.outdate!(conversation, resolved_at)
    return unless AccountModules.enabled?(conversation.account, :ai_agents)

    Crm::Ai::PendingAfterCloseJob.set(wait: WAIT).perform_later(conversation.id, resolved_at.iso8601(6))
  end

  def initialize(conversation, resolved_at:)
    @conversation = conversation
    @account = conversation.account
    @resolved_at = resolved_at
  end

  # The Crm::Ai::Result, or nil when nothing was read. With two calls, the one
  # to try again (rate_limited) wins.
  def perform
    return unless @conversation.resolved? && AccountModules.enabled?(@account, :ai_agents) && Crm::AiTeam.blocked_reason(@account).nil?

    Crm::Ai::PendingAnalysis.once(@conversation) { read }
  end

  private

  def read
    choice = pending_choice
    learning = Crm::Ai::ResolveLearning.new(@conversation)
    return analyse(choice) unless learning.due?
    return learning.perform(pending: Crm::Ai::PendingPart.new(nil, @conversation, choice)) if choice && main_ai?(choice)

    results = [(analyse(choice) if choice), learning.perform].compact
    results.find { |result| result.error_code.to_s == 'rate_limited' } || results.first
  end

  # The AI that would find what is left to do, or nil when this conversation is not read for it.
  def pending_choice
    return unless readable? && needed? && within_limit?

    Crm::Ai::PendingAnalysisTargets.choice(@account)
  end

  def analyse(choice)
    Crm::Ai::PendingAnalysis.new(@conversation, provider: choice).perform if choice
  end

  def main_ai?(choice)
    main = Crm::Ai::AccountProvider.without_agent(@account)
    choice.provider == main.provider && choice.model == main.model
  end

  def readable?
    @conversation.resolved? && !@conversation.group_chat? && !Conversations::ChannelRule.email_conversation?(@conversation) &&
      !Conversations::ChannelRule.phone_conversation?(@conversation) && public_messages.incoming.exists?
  end

  def needed?
    row = CrmAiConversationAnalysis.find_by(conversation_id: @conversation.id)
    return true if row.nil?
    return false if row.queued_run_id.present? || (row.analyzed_at.present? && row.analyzed_at >= @resolved_at)

    row.settled_by_id.nil? || row.changed_since?(public_messages.maximum(:id))
  end

  def within_limit?
    CrmAiUsage.where(account_id: @account.id, feature: Crm::Ai::PendingAnalysis::FEATURE, background_run_id: nil)
              .where(created_at: 24.hours.ago..).count < DAILY_LIMIT
  end

  def public_messages
    @conversation.messages.where(private: false, message_type: %i[incoming outgoing])
  end
end
