# Atendimento: tabs Fila (waiting for a person), Automático (an AI answers)
# and Minhas (assigned to me), with "Assumir" and "Transferir". Conversations
# are addressed by their display id, as in the rest of the dashboard.
class Api::V1::Accounts::Crm::AttendanceController < Api::V1::Accounts::Crm::BaseController
  PER_PAGE = 25
  PREVIEW_CHARS = 140

  before_action :fetch_conversation, except: [:index]

  def index
    authorize Conversation, :index?, policy_class: CrmAttendancePolicy
    @tab = Crm::Attendance::TABS.include?(params[:tab]) ? params[:tab] : 'queue'
    @counts = attendance.counts
    @page = [params[:page].to_i, 1].max
    @conversations = page_of(attendance.conversations(@tab))
    @previews = previews
    @owners = owners
    @paused_reasons = CrmAiHandoff.paused.where(conversation_id: @conversations.map(&:id)).pluck(:conversation_id, :reason).to_h
  end

  def take
    authorize @conversation, :take?, policy_class: CrmAttendancePolicy
    handover(&:take!)
  end

  def transfer
    authorize @conversation, :transfer?, policy_class: CrmAttendancePolicy
    assignee = params[:assignee_id].present? ? Current.account.users.find(params[:assignee_id]) : nil
    team = params[:team_id].present? ? Current.account.teams.find(params[:team_id]) : nil
    handover { |service| service.transfer!(assignee: assignee, team: team, note: params[:note]) }
  end

  # Who the conversation can be passed to: people of its inbox and the teams.
  def targets
    authorize @conversation, :targets?, policy_class: CrmAttendancePolicy
    agents = @conversation.inbox.assignable_agents.sort_by { |agent| agent.name.to_s.downcase }
    render json: { agents: agents.map { |agent| { id: agent.id, name: agent.name } },
                   teams: Current.account.teams.order(:name).map { |team| { id: team.id, name: team.name } } }
  end

  private

  def attendance
    @attendance ||= Crm::Attendance.new(account: Current.account, user: current_user, administrator: Current.account_user.administrator?)
  end

  def fetch_conversation
    @conversation = attendance.visible.find_by!(display_id: params[:id])
  end

  def handover
    yield Crm::AttendanceHandover.new(conversation: @conversation, user: current_user)
    @conversation.reload
    render :show
  rescue Crm::AttendanceHandover::Error => e
    render json: { message: e.message, error: e.key }, status: :unprocessable_content
  end

  # The queue shows who waits longest first; the other tabs the latest activity.
  def page_of(scope)
    table = Conversation.arel_table
    scope = if @tab == 'queue'
              scope.order(table[:waiting_since].asc.nulls_last, table[:id].asc)
            else
              scope.order(last_activity_at: :desc, id: :desc)
            end
    scope.includes(:inbox, :contact, :assignee, :team).offset((@page - 1) * PER_PAGE).limit(PER_PAGE).to_a
  end

  # Last customer message of each listed conversation, in one query.
  def previews
    last_ids = Message.where(conversation_id: @conversations.map(&:id), message_type: :incoming, private: false)
                      .unscope(:order).group(:conversation_id).select(Message.arel_table[:id].maximum)
    Message.where(id: last_ids).unscope(:order).pluck(:conversation_id, :content).to_h
           .transform_values { |content| content.to_s.squish.truncate(PREVIEW_CHARS) }
  end

  # Seller who owns each listed contact.
  def owners
    CrmContactOwner.current(Current.account).where(contact_id: @conversations.map(&:contact_id)).includes(:user)
                   .to_h { |owner| [owner.contact_id, owner.user] }
  end
end
