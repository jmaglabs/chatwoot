class Api::V1::Accounts::AgentsController < Api::V1::Accounts::BaseController
  # The people of the account and their access belong to every system.
  account_system :any
  before_action :fetch_agent, except: [:create, :index, :bulk_create]
  before_action :check_authorization

  def index
    @agents = agents
  end

  def create
    builder = AgentBuilder.new(
      email: new_agent_params['email'],
      name: new_agent_params['name'],
      role: new_agent_params['role'],
      custom_role_id: new_agent_params['custom_role_id'],
      availability: new_agent_params['availability'],
      auto_offline: new_agent_params['auto_offline'],
      systems: new_agent_params['systems'],
      inviter: current_user,
      account: Current.account
    )

    @agent = builder.perform
  rescue AgentBuilder::LimitExceededError => e
    render_payment_required(e.message)
  end

  def update
    account_user = @agent.current_account_user
    account_user.assign_attributes(agent_params.slice(*account_user_attributes).compact)
    # Blank takes the person back to the fixed role, so it is not dropped as the others.
    account_user.custom_role_id = agent_params[:custom_role_id].presence if agent_params.key?(:custom_role_id)
    # The systems the person opens (AccountSystems); an empty list is refused by the model.
    account_user.systems = agent_params[:systems] if agent_params.key?(:systems)

    keep_an_administrator(account_user, leaving: account_user.role_changed?(from: 'administrator')) do
      @agent.update!(agent_params.slice(:name).compact)
      account_user.save!
    end
  end

  def destroy
    account_user = @agent.current_account_user
    keep_an_administrator(account_user, leaving: account_user.administrator?) do
      account_user.destroy!
      delete_user_record(@agent)
      head :ok
    end
  end

  def bulk_create
    emails = params[:emails]

    bulk_create_agents(emails)
    # This endpoint is used to bulk create agents during onboarding
    # onboarding_step key in present in Current account custom attributes, since this is a one time operation
    clear_onboarding_step
    head :ok
  rescue AgentBuilder::LimitExceededError => e
    render_payment_required(e.message)
  end

  private

  def check_authorization
    super(User)
  end

  def fetch_agent
    @agent = agents.find(params[:id])
  end

  # An account without administrators cannot manage its own team. The lock covers two requests at once.
  def keep_an_administrator(account_user, leaving:)
    return yield unless leaving

    Current.account.with_lock do
      next yield if Current.account.account_users.administrator.where.not(id: account_user.id).exists?

      render json: { error: I18n.t('errors.account_user.last_administrator') }, status: :unprocessable_content
    end
  end

  def account_user_attributes
    [:role, :availability, :auto_offline]
  end

  def allowed_agent_params
    [:name, :email, :role, :custom_role_id, :availability, :auto_offline, { systems: [] }]
  end

  def agent_params
    params.require(:agent).permit(allowed_agent_params)
  end

  def new_agent_params
    params.require(:agent).permit(:email, :name, :role, :custom_role_id, :availability, :auto_offline, systems: [])
  end

  def agents
    @agents ||= Current.account.users.order_by_full_name.includes(:account_users, { avatar_attachment: [:blob] })
  end

  def bulk_create_agents(emails)
    email_limit_error = nil

    Current.account.with_lock do
      raise AgentBuilder::LimitExceededError if emails.count > available_agent_count

      emails.each do |email|
        create_agent_from_email(email)
      rescue CustomExceptions::Account::EmailLimitExceeded => e
        email_limit_error = e
      end
    end

    raise email_limit_error if email_limit_error
  end

  def create_agent_from_email(email)
    builder = AgentBuilder.new(
      email: email,
      name: email.split('@').first,
      inviter: current_user,
      account: Current.account
    )
    builder.perform
  rescue ActiveRecord::RecordInvalid => e
    Rails.logger.info "[Agent#bulk_create] ignoring email #{email}, errors: #{e.record.errors}"
  end

  def clear_onboarding_step
    Current.account.custom_attributes.delete('onboarding_step')
    Current.account.save!
  end

  def available_agent_count
    Current.account.usage_limits[:agents] - Current.account.account_users.count
  end

  def delete_user_record(agent)
    DeleteObjectJob.perform_later(agent) if agent.reload.account_users.blank?
  end
end
