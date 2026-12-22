class InboxPolicy < ApplicationPolicy
  class Scope
    attr_reader :user_context, :user, :scope, :account, :account_user

    def initialize(user_context, scope)
      @user_context = user_context
      @user = user_context[:user]
      @account = user_context[:account]
      @account_user = user_context[:account_user]
      @scope = scope
    end

    def resolve
      user.assigned_inboxes
    end
  end

  def index?
    true
  end

  def show?
    # FIXME: for agent bots, lets bring this validation to policies as well in future
    return true if @user.is_a?(AgentBot)

    Current.user.assigned_inboxes.include? record
  end

  def assignable_agents?
    true
  end

  def agent_bot?
    true
  end

  def message_templates?
    true
  end

  # Campaigns of an inbox the person is in.
  def campaigns?
    @account_user.allowed?('campaign_manage') && show?
  end

  # WhatsApp templates of an inbox the person is in.
  def manage_templates?
    @account_user.allowed?('template_manage') && show?
  end

  # Who answers in the inbox (an AI agent or router), for an inbox the person is in.
  def ai_agents?
    @account_user.allowed?('ai_agent_manage') && show?
  end

  def create?
    @account_user.administrator?
  end

  def update?
    @account_user.administrator?
  end

  def destroy?
    @account_user.administrator?
  end

  def set_agent_bot?
    @account_user.administrator?
  end

  def avatar?
    @account_user.administrator?
  end

  def sync_templates?
    manage_templates?
  end

  def whatsapp_business_management_token?
    @account_user.administrator?
  end

  def whatsapp_account_notices?
    @account_user.administrator?
  end

  def health?
    @account_user.administrator?
  end

  def reset_secret?
    @account_user.administrator?
  end

  def rotate_hmac_token?
    @account_user.administrator?
  end

  def crm_send_guard?
    @account_user.present? && @account_user.administrator?
  end
end
