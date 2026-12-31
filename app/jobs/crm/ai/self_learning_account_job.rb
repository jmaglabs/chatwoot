# Self-learning run of one account (see Crm::Ai::SelfLearning), next to
# the review of conversations its AI agents could not solve (see
# Crm::Ai::InstructionCoach). Both only create suggestions for an administrator.
# With the Curador de conhecimento on "Só quando eu pedir" or "A cada conversa
# resolvida" (Crm::Ai::ResolveLearning), only the review runs;
# with the audit on too, as its daily round also learns (Crm::Ai::DailyRound).
class Crm::Ai::SelfLearningAccountJob < ApplicationJob
  queue_as :low

  # One reading a day: a review that failed runs again, its reading does not.
  SAME_DAY = 12.hours

  def perform(account_id)
    account = Account.find_by(id: account_id)
    return unless account && AccountModules.enabled?(account, 'ai_agents')

    # Each part is one row in Uso da IA > Em segundo plano, with its AI calls.
    # The review goes first: what it reads counts for the limit of the reading,
    # which starts even when the review fails.
    begin
      CrmAiBackgroundRun.track(account: account, kind: Crm::Ai::InstructionCoach::FEATURE) do |run|
        Crm::Ai::InstructionCoach.new(account).perform(run: run)
      end
    ensure
      start_reading(account)
    end
  end

  private

  # The reading goes in batches (Crm::Ai::DailyReadingJob); one still going
  # from the day before goes on, and the next one starts where it ends.
  def start_reading(account)
    kind = Crm::Ai::SelfLearning::FEATURE
    setting = CrmAiSetting.for(account)
    return if setting.learning_on_demand? || setting.learning_on_resolve? || Crm::Ai::DailyRound.reads?(account)
    return if Crm::Ai::DailyReadingJob.running?(account, kind) || read_today?(account, kind)

    Crm::Ai::DailyReadingJob.start!(account, kind)
  end

  def read_today?(account, kind)
    CrmAiBackgroundRun.where(account_id: account.id, kind: kind, started_at: SAME_DAY.ago..).exists?(["details ? 'daily'"])
  end
end
