# Self-learning run of one account (see Crm::Ai::SelfLearning), followed by
# the review of conversations its AI agents could not solve (see
# Crm::Ai::InstructionCoach). Both only create suggestions for an administrator.
# With the Curador de conhecimento on "Só quando eu pedir", only the review runs.
class Crm::Ai::SelfLearningAccountJob < ApplicationJob
  queue_as :low

  def perform(account_id)
    account = Account.find_by(id: account_id)
    return unless account && AccountModules.enabled?(account, 'ai_agents')

    # Each part is one row in Uso da IA > Em segundo plano, with its AI calls.
    unless CrmAiSetting.for(account).learning_on_demand?
      CrmAiBackgroundRun.track(account: account, kind: 'self_learning') { |run| Crm::Ai::SelfLearning.new(account).perform(run: run) }
    end
    CrmAiBackgroundRun.track(account: account, kind: 'instruction_coach') do |run|
      Crm::Ai::InstructionCoach.new(account).perform(run: run)
    end
  end
end
