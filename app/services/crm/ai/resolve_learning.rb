# "Aprender" with "A cada conversa resolvida" (CrmAiSetting#resolve_learning?):
# whether the conversation just resolved is read, and its reading
# (Crm::Ai::SelfLearningResolve), run by Crm::Ai::PendingAfterClose. It is read when
# a person answered in it or told the AI what to say, something was said since its
# last reading, and it is not a group. At most the "No máximo" of the Curador in
# 24 hours or, without one, DAILY_LIMIT: resolving hundreds at once must not become
# a bill nobody expected.
class Crm::Ai::ResolveLearning
  DAILY_LIMIT = 200

  def initialize(conversation)
    @conversation = conversation
    @account = conversation.account
  end

  def due?
    settings.resolve_learning? && !@conversation.group_chat? && taught? && said_since_read? && within_limit?
  end

  # pending: a Crm::Ai::PendingPart without a run. Returns the Crm::Ai::Result.
  def perform(pending: nil)
    Crm::Ai::SelfLearning.new(@account, rates: false).learn_resolved(@conversation, pending: pending)
  end

  private

  def settings
    @settings ||= CrmAiSetting.for(@account)
  end

  def taught?
    Crm::Ai::SelfLearning.human_replies(@account, imported: false).exists?(conversation_id: @conversation.id) ||
      Crm::AiAgents::Guidance.notes(@conversation).exists?
  end

  def said_since_read?
    read = CrmAiLearningRead.find_by(conversation_id: @conversation.id)
    read.nil? || Crm::Ai::SelfLearning.resolved_messages(@conversation).exists?(['messages.created_at > ?', read.read_at])
  end

  # The readings of a period and of every day have a run; the ones of a resolved conversation do not.
  def within_limit?
    CrmAiUsage.where(account_id: @account.id, feature: Crm::Ai::SelfLearning::FEATURE, background_run_id: nil)
              .where(created_at: 24.hours.ago..).where.not(status: CrmAiUsage::BLOCKED_STATUSES)
              .count < (settings.learning_daily_limit || DAILY_LIMIT)
  end
end
