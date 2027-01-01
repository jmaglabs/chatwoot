# A person approves or rejects a proposal of an agent of the Equipe de IA (the
# buttons of the Central de IA and of the Registro de atividades).
#
# Who may decide: the person who asked or an administrator, while the agent is
# switched on and their role ("Funções") allows that agent (and, for the first
# contact of the Qualificador, campaign_manage). Each proposal is
# decided once (a second tap gets AlreadyDecided). Approving runs the action
# now, by a person, so the limits of the agent (for acting alone) do not apply.
#
#   Crm::AiTeam::Decision.new(activity, account_user).approve!  # => the activity, approved, with the result
class Crm::AiTeam::Decision
  class NotAllowed < StandardError; end
  class AlreadyDecided < StandardError; end
  # The approved action cannot run now (the message says why); the proposal still waits.
  class Failed < StandardError; end

  # What approving each agent's proposal does (with the person who approved).
  RUNNERS = {
    'prospector' => lambda { |activity, _user|
      Crm::AiTeam::Prospector::Leads.new(activity.account, query: activity.payload['query'], leads: activity.payload['leads']).create
    },
    'qualifier' => ->(activity, user) { Crm::AiTeam::Qualifier::Approval.run(activity, user) },
    'builder' => ->(activity, user) { Crm::AiTeam::Builder::Approval.run(activity, user) },
    'curator' => ->(activity, user) { Crm::AiTeam::Curator::Approval.run(activity, user) },
    'coordinator' => ->(activity, user) { Crm::AiTeam::Coordinator::Approval.run(activity, user) }
  }.freeze

  def initialize(activity, account_user)
    @activity = activity
    @account_user = account_user
  end

  def approve!
    decide('approved') { RUNNERS.fetch(@activity.agent_kind).call(@activity, @account_user.user) }
  end

  def reject!
    decide('rejected') { {} }
  end

  private

  def decide(status)
    check!
    @activity.with_lock do
      raise AlreadyDecided unless @activity.proposed?

      @activity.decide!(status, @account_user.user, yield)
    end
    mark_buttons(status)
    @activity
  end

  def check!
    kind = @activity.agent_kind
    raise NotAllowed unless @activity.kind == 'proposal' && RUNNERS.key?(kind)
    raise NotAllowed unless @account_user.administrator? || @activity.user_id == @account_user.user_id
    raise NotAllowed unless agent_allowed?(kind)
  end

  def agent_allowed?(kind)
    return false unless Crm::AiTeam::Catalog.allowed?(@account_user, kind) && CrmAiTeamAgent.for(@activity.account, kind).switched_on?

    !first_contact? || Crm::AiTeam::Qualifier::FirstContact.allowed?(@account_user)
  end

  # Sending the first WhatsApp contact also needs the permission of the campaigns (approving sends it).
  def first_contact?
    @activity.agent_kind == 'qualifier' && @activity.payload.to_h['action'] == 'first_contact'
  end

  # The buttons of the answer in the chat show the decision instead.
  def mark_buttons(status)
    return if @activity.thread_id.nil?

    CrmAiTeamMessage.where(account_id: @activity.account_id, thread_id: @activity.thread_id)
                    .where('actions @> ?', [{ activity_id: @activity.id }].to_json).find_each do |message|
      actions = message.actions.map { |action| action['activity_id'] == @activity.id ? action.merge('decision' => status) : action }
      message.update!(actions: actions)
    end
  end
end
