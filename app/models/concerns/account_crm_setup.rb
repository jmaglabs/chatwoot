# "Configuração inicial": the first steps of an account (channels, AI key and
# limit, first AI agent). It opens by itself for an administrator while the
# account has no AI agent and nobody finished or skipped it. The answer is kept
# in custom_attributes['crm_setup'] ({ status, at, by }); it is never asked again
# after that, but an administrator can open the screen at any time.
module AccountCrmSetup
  extend ActiveSupport::Concern

  CRM_SETUP_KEY = 'crm_setup'.freeze
  CRM_SETUP_ENDINGS = %w[done skipped].freeze

  # 'pending' (opens by itself), 'done', 'skipped' or 'not_needed' (the account
  # already has an AI agent, or the AI agents module is off).
  def crm_setup_status
    ending = custom_attributes&.dig(CRM_SETUP_KEY, 'status')
    return ending if CRM_SETUP_ENDINGS.include?(ending)
    return 'not_needed' unless AccountModules.enabled?(self, 'ai_agents')
    return 'not_needed' if CrmAiAgent.exists?(account_id: id)

    'pending'
  end

  def crm_setup_pending?
    crm_setup_status == 'pending'
  end

  def finish_crm_setup!(ending, user)
    raise ArgumentError, "invalid crm setup ending: #{ending.inspect}" unless CRM_SETUP_ENDINGS.include?(ending)

    self.custom_attributes = (custom_attributes || {}).merge(
      CRM_SETUP_KEY => { 'status' => ending, 'at' => Time.current.utc.iso8601, 'by' => user&.id }
    )
    save!
  end
end
