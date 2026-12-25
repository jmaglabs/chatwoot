# Self-learning run of one account (see Crm::Ai::SelfLearning), next to
# the review of conversations its AI agents could not solve (see
# Crm::Ai::InstructionCoach). Both only create suggestions for an administrator.
# With the Curador de conhecimento on "Só quando eu pedir", only the review runs.
class Crm::Ai::SelfLearningAccountJob < ApplicationJob
  queue_as :low

  def perform(account_id)
    account = Account.find_by(id: account_id)
    return unless account && AccountModules.enabled?(account, 'ai_agents')

    # Each part is one row in Uso da IA > Em segundo plano, with its AI calls.
    # The reading goes in batches (Crm::Ai::DailyReadingJob); one still going
    # from the day before goes on, and the next one starts where it ends.
    if !CrmAiSetting.for(account).learning_on_demand? && !Crm::Ai::DailyReadingJob.running?(account, Crm::Ai::SelfLearning::FEATURE)
      Crm::Ai::DailyReadingJob.start!(account, Crm::Ai::SelfLearning::FEATURE)
    end
    CrmAiBackgroundRun.track(account: account, kind: 'instruction_coach') do |run|
      Crm::Ai::InstructionCoach.new(account).perform(run: run)
    end
  end
end
