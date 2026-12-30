# Atendimento: tabs Fila (nobody has it, neither the AI nor a person),
# Aguardando orientação (the AI asked for a person and nobody attended it yet),
# Com a IA (an AI answers), Minhas (only I have it), Compartilhadas (I and
# somebody else have it), Com a equipe (other people have it) and Pendências
# (what the AI found still waiting for the team, see Crm::Ai::PendingAnalysis),
# with "Assumir" (take_over: an administrator takes it from a colleague) and
# "Transferir". Each conversation comes once, with its AI
# alerts (handoff and cases) on it. Conversations are addressed by their display
# id, as in the rest of the dashboard.
#
# index params: tab; type (guidance: handoff or case; pending: needs_reply or
# team_promise); late (4, 24 or 48): only the customers waiting for more than
# these hours, in every tab but Pendências; assignee_id,
# team_id and inbox_id (Com a equipe only, which also sends meta.team: who has
# how many, and its teams and inboxes for the filters); conversation_id
# (display id): that conversation alone, whatever its tab, for links from a
# conversation or an old Central de alertas address; q: search by contact name,
# email or phone, conversation number or the customer's last message. The search
# and late narrow every tab (the counts say where the matches are).
#
# Fila and Aguardando orientação start with who waits longest, as does any tab
# narrowed by late; meta.type_counts says how many of the AI's requests there
# are of each kind.
class Api::V1::Accounts::Crm::AttendanceController < Api::V1::Accounts::Crm::BaseController
  PER_PAGE = 25
  PREVIEW_CHARS = 140

  before_action :fetch_conversation, except: [:index]

  def index
    authorize Conversation, :index?, policy_class: CrmAttendancePolicy
    @tab = Crm::Attendance::TABS.include?(params[:tab]) ? params[:tab] : 'queue'
    @type = type_filter
    @query = search_query
    @late = late_filter
    @counts = attendance.counts(query: @query, late: @late)
    @type_counts = attendance.guidance_type_counts(query: @query, late: @late) if @tab == 'guidance'
    @team_summary = attendance.team_summary(team_filters, query: @query, late: @late) if @tab == 'team'
    @page = [params[:page].to_i, 1].max
    @conversations = page_of(listed)
    load_card_details
  end

  def take
    authorize @conversation, :take?, policy_class: CrmAttendancePolicy
    take_over = Current.account_user.administrator? && ActiveModel::Type::Boolean.new.cast(params[:take_over])
    handover { |service| service.take!(take_over: take_over) }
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

  # What each card of the page shows besides the conversation itself.
  def load_card_details
    @previews = previews
    @who = Crm::AttendanceWho.new(Current.account, @conversations).details
    @takers = attendance.takers(@conversations.map(&:id))
    @owners = owners
    @ai_blocked_contact_ids = ai_blocked_contact_ids
    @paused_reasons = paused_reasons
    @alerts = attendance.alerts_for(@conversations.map(&:id))
    @needs_guidance_ids = needs_guidance_ids
    @analyses = analyses
  end

  def attendance
    @attendance ||= Crm::Attendance.new(account: Current.account, user: current_user, administrator: Current.account_user.administrator?)
  end

  # The type filter narrows Aguardando orientação and Pendências.
  def type_filter
    types = { 'guidance' => Crm::Attendance::GUIDANCE_TYPES, 'pending' => CrmAiConversationAnalysis::PENDING }[@tab]
    types&.include?(params[:type]) ? params[:type] : nil
  end

  # What the AI found in each listed conversation whose attendance ended (Crm::Ai::PendingAnalysis),
  # with the module on.
  def analyses
    return {} unless AccountModules.enabled?(Current.account, :ai_agents)

    ids = @conversations.select { |conversation| CrmAiConversationAnalysis.closed?(conversation) }.map(&:id)
    newest = CrmAiConversationAnalysis.newest_message_ids(ids)
    CrmAiConversationAnalysis.where(conversation_id: ids).standing.to_h { |row| [row.conversation_id, row.summary(newest[row.conversation_id])] }
  end

  # A link to one conversation shows it alone, whatever the search says.
  def search_query
    params[:conversation_id].present? ? nil : Crm::AttendanceSearch.new(Current.account, params[:q]).text
  end

  def late_filter
    hours = Integer(params[:late], exception: false)
    hours if Crm::Attendance::LATE_HOURS.include?(hours)
  end

  # Only "Com a equipe" filters by person, team and inbox.
  def team_filters
    return {} unless @tab == 'team'

    Crm::Attendance::TEAM_FILTERS.index_with { |key| params[key].presence }.compact
  end

  def paused_reasons
    CrmAiHandoff.paused.where(conversation_id: @conversations.map(&:id)).pluck(:conversation_id, :reason).to_h
  end

  # Conversations of the page that only go back to the AI with guidance.
  def needs_guidance_ids
    Crm::AiAgents::GiveBack.needs_guidance_ids(Current.account, @alerts[:handoffs].keys)
  end

  def listed
    return attendance.visible.where(display_id: params[:conversation_id]) if params[:conversation_id].present?

    attendance.conversations(@tab, type: @type, filters: team_filters, query: @query, late: @late)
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

  # Who waits longest first where a person has to act (Fila, Aguardando
  # orientação and the late ones); Pendências the ones waiting for a reply
  # first; the other tabs the latest activity.
  def page_of(scope)
    scope = case @tab
            when 'pending' then pending_order(scope)
            when 'queue', 'guidance' then waiting_longest(scope)
            else @late ? waiting_longest(scope) : scope.order(last_activity_at: :desc, id: :desc)
            end
    scope.includes(:inbox, :contact, :assignee, :team, :co_assignees, :invited_people).offset((@page - 1) * PER_PAGE).limit(PER_PAGE).to_a
  end

  def waiting_longest(scope)
    table = Conversation.arel_table
    scope.order(table[:waiting_since].asc.nulls_last, table[:id].asc)
  end

  def pending_order(scope)
    scope.joins('INNER JOIN crm_ai_conversation_analyses ON crm_ai_conversation_analyses.conversation_id = conversations.id')
         .order(Arel.sql("CASE crm_ai_conversation_analyses.situation WHEN 'needs_reply' THEN 0 ELSE 1 END"),
                last_activity_at: :desc, id: :desc)
  end

  # Last customer message of each listed conversation, in one query.
  def previews
    last_ids = Message.where(conversation_id: @conversations.map(&:id), message_type: :incoming, private: false)
                      .unscope(:order).group(:conversation_id).select(Message.arel_table[:id].maximum)
    Message.where(id: last_ids).unscope(:order).pluck(:conversation_id, :content).to_h
           .transform_values { |content| content.to_s.squish.truncate(PREVIEW_CHARS) }
  end

  # Listed contacts the AI never answers (CrmContactAiBlock), for the "IA bloqueada" badge.
  def ai_blocked_contact_ids
    CrmContactAiBlock.where(account_id: Current.account.id, contact_id: @conversations.map(&:contact_id)).pluck(:contact_id).to_set
  end

  # Seller who owns each listed contact.
  def owners
    CrmContactOwner.current(Current.account).where(contact_id: @conversations.map(&:contact_id)).includes(:user)
                   .to_h { |owner| [owner.contact_id, owner.user] }
  end
end
