# Self-learning run of one account (see Crm::Ai::SelfLearning), next to
# the review of conversations its AI agents could not solve (see
# Crm::Ai::InstructionCoach). Both only create suggestions for an administrator.
# With the Curador de conhecimento on "Só quando eu pedir", only the review runs;
# with the audit on too, as its daily round also learns (Crm::Ai::DailyRound).
class Crm::Ai::SelfLearningAccountJob < ApplicationJob
  queue_as :low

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
    return if CrmAiSetting.for(account).learning_on_demand? || Crm::Ai::DailyRound.reads?(account)
    return if Crm::Ai::DailyReadingJob.running?(account, kind)

    Crm::Ai::DailyReadingJob.start!(account, kind)
  end
end
