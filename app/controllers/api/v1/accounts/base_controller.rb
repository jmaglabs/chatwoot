class Api::V1::Accounts::BaseController < Api::BaseController
  include SwitchLocale
  include EnsureCurrentAccountHelper
  include MfaEnforcementGuard
  include AccountModuleGuard
  include AccountSystemGuard
  before_action :current_account
  before_action :validate_token_api_access, if: :authenticate_by_access_token?
  before_action :check_account_mfa_enforcement, if: :authenticate_by_access_token?
  around_action :switch_locale_using_account_locale
  # After the locale, so the refusal comes in the language of the person.
  before_action :ensure_account_system!
  before_action :ensure_bot_module_enabled, if: -> { @resource.is_a?(AgentBot) }

  private

  # What the role of the person lets them do (CustomRole::PERMISSIONS), where there is no record to authorize.
  def require_permission!(permission)
    raise Pundit::NotAuthorizedError unless Current.account_user&.allowed?(permission)
  end

  # Same, for what the agent bots also do: they have no role in the account.
  def require_team_permission!(permission)
    require_permission!(permission) unless Current.user.is_a?(AgentBot)
  end

  def validate_token_api_access
    return if Current.account.api_and_webhooks_enabled?

    render json: { error: 'API access is not enabled for this account' }, status: :forbidden
  end

  # Bot tokens stop working while the bot's module is off for the account.
  def ensure_bot_module_enabled
    ensure_account_module!(@resource.crm_ai_agent? ? 'ai_agents' : 'agent_bots')
  end
end
