# Puts every AI agent, router and AI without an agent of the account on "IA principal da conta" (the
# list of Configurações da IA), so that changing the list changes them all. The drafts follow, else
# publishing one would undo it; each agent gets a version in its history.
#
#   Crm::Ai::UseAccountAi.new(account, user: user).perform
class Crm::Ai::UseAccountAi
  CHOICE = { 'provider' => Crm::Ai::AccountProvider::ACCOUNT, 'model' => nil }.freeze

  def initialize(account, user:)
    @account = account
    @user = user
  end

  def perform
    CrmAiSetting.transaction do
      agents.find_each { |agent| switch(agent) }
      CrmAiRouter.where(account_id: @account.id).where('provider IS DISTINCT FROM ?', CHOICE['provider']).find_each do |router|
        router.assign_attributes(CHOICE)
        router.save!(validate: false)
      end
      switch_settings
    end
  end

  private

  def agents
    scope = CrmAiAgent.where(account_id: @account.id)
    scope.where('provider IS DISTINCT FROM :own', own: CHOICE['provider'])
         .or(scope.where("draft IS NOT NULL AND draft ->> 'provider' IS DISTINCT FROM ?", CHOICE['provider']))
  end

  def switch(agent)
    Crm::AiAgents::Versions.new(agent, user: @user).change_with_draft!('account_ai') do
      draft = agent.draft&.merge(CHOICE)
      agent.update_columns(**CHOICE.symbolize_keys, draft: draft, updated_at: Time.current) # rubocop:disable Rails/SkipsModelValidations
    end
  end

  # AI without an agent that is off stays off.
  def switch_settings
    setting = CrmAiSetting.for(@account)
    setting.agentless_provider = CHOICE['provider'] if setting.agentless_provider
    setting.default_agent_provider = CHOICE['provider']
    setting.save!
  end
end
