# AI agents of the account, the inboxes where they answer and the agents each
# one may pass a conversation to (route_agent_ids). Administrators only. Where an
# agent answers is chosen in the settings of each inbox (Inboxes::AiAgentsController).
#
#   PATCH  /ai_agents/:id          changes the published configuration right away
#                                  (also `enabled`, on or off)
#   PUT    /ai_agents/:id/draft    keeps changes aside; customers see nothing
#   DELETE /ai_agents/:id/draft
#   POST   /ai_agents/:id/publish  publishes the fields sent, or the saved draft
#   POST   /ai_agents/:id/test     one answer for a made-up conversation; sends nothing
#   POST   /ai_agents/:id/test_media  reads an audio, a photo or a PDF (file) for the test conversation
#   POST   /ai_agents/:id/ask     somebody of the company asks for a piece of work (Crm::AiAgents::Work)
class Api::V1::Accounts::Crm::AiAgentsController < Api::V1::Accounts::Crm::BaseController
  include CrmAiAgentErrors

  requires_account_module :ai_agents
  PERMITTED = %i[name provider model routing_description instructions knowledge_scope handoff_team_id handoff_assignee_id handoff_message
                 hear_audio see_images read_pdfs see_videos closed_on_holidays out_of_hours_message web_search web_search_provider
                 voice_reply voice_provider voice_id voice_speed media_creation image_model video_model action_autonomy].freeze
  LISTS = %i[capabilities route_agent_ids consult_agent_ids knowledge_item_ids knowledge_file_ids].freeze

  before_action :fetch_agent, except: %i[index create]

  def index
    authorize CrmAiAgent, :index?
    @agents = agent_scope.order(:name, :id)
  end

  def show
    authorize @agent
  end

  def create
    authorize CrmAiAgent, :create?
    @agent = CrmAiAgent.new(account: Current.account)
    CrmAiAgent.transaction do
      save_agent
      versions.record('created')
    end
    render_agent(:created)
  end

  def update
    authorize @agent
    versions.change!('edited') { save_agent }
    render_agent
  end

  def destroy
    authorize @agent
    @agent.destroy!
    head :no_content
  end

  def save_draft
    authorize @agent, :update?
    versions.save_draft!(config_params)
    render_agent
  end

  def discard_draft
    authorize @agent, :update?
    versions.discard_draft!
    render_agent
  end

  def publish
    authorize @agent, :update?
    versions.publish!(config_params)
    render_agent
  end

  def test
    authorize @agent, :update?
    messages = params.permit(messages: %i[role content kind photo pdf video])[:messages]
    run = Crm::AiAgents::TestRun.new(agent: @agent, messages: messages, config: config_params(params.fetch(:config, {})),
                                     answering_id: params[:answering_id], transfers: params[:transfers])
    render json: { payload: run.perform }
  rescue Crm::AiAgents::TestRun::InvalidConversation
    render_test_error(:test_message_blank)
  rescue Crm::AiAgents::TestMedia::PhotoGone
    render_test_error(:test_photo_gone)
  rescue Crm::AiAgents::TestMedia::PdfGone
    render_test_error(:test_pdf_gone)
  rescue Crm::AiAgents::TestMedia::VideoGone
    render_test_error(:test_video_gone)
  end

  def test_media
    authorize @agent, :update?
    media = Crm::AiAgents::TestMedia.new(agent: @agent, file: params[:file], config: config_params(params.fetch(:config, {})),
                                         answering_id: params[:answering_id])
    render json: { payload: media.perform }
  rescue Crm::AiAgents::TestMedia::Refused => e
    render_test_error(e.message)
  end

  def ask
    authorize @agent, :update?
    messages = params.permit(messages: %i[role content])[:messages]
    outcome = Crm::AiAgents::Work.new(@agent).perform(Array(messages).map(&:to_h))
    return render json: { reply: outcome.reply } if outcome.ok?

    render json: { error: 'failed', reason: outcome.reason }, status: :unprocessable_entity
  rescue Crm::AiAgents::Work::InvalidMessages
    render json: { error: 'invalid_messages' }, status: :unprocessable_entity
  end

  private

  def render_test_error(key)
    render json: { message: CrmAiAgent.error_text(key) }, status: :unprocessable_entity
  end

  def agent_scope
    CrmAiAgent.where(account_id: Current.account.id).includes(:inboxes, :route_targets, :handoff_team, :handoff_assignee,
                                                              :draft_mcp_access, :fallback_routers, router_intents: :crm_ai_router)
  end

  def fetch_agent
    @agent = agent_scope.find(params[:id])
  end

  def versions
    Crm::AiAgents::Versions.new(@agent, user: Current.user)
  end

  def render_agent(status = :ok)
    fetch_agent_again
    render :show, status: status
  end

  # The associations loaded before a change are old.
  def fetch_agent_again
    @agent = agent_scope.find(@agent.id)
  end

  def save_agent
    @agent.enabled = ActiveModel::Type::Boolean.new.cast(params[:enabled]) != false if params.key?(:enabled)
    Crm::AiAgents::Config.apply!(@agent, config_params)
  end

  # Fields of the configuration that came in the request.
  def config_params(source = params)
    attrs = source.permit(*PERMITTED).to_h
    LISTS.each { |key| attrs[key] = Array(source[key]) if source.key?(key) }
    attrs[:capabilities] = attrs[:capabilities].map(&:to_s) if attrs.key?(:capabilities)
    { schedule: :schedule_param, filters: :filters_param, tool_choices: :tool_choices_param }.each do |key, reader|
      attrs[key] = send(reader, source[key]) if source.key?(key)
    end
    attrs
  end

  # [{ tool_id, mode }]; checked by the agent.
  def tool_choices_param(value)
    Array(value).select { |choice| choice.respond_to?(:permit) }.map { |choice| choice.permit(:tool_id, :mode).to_h }
  end

  # Seven days, each { start, end } or null; null for always.
  def schedule_param(value)
    return if value.blank?

    Array(value).map { |day| day.respond_to?(:permit) ? day.permit(:start, :end).to_h : nil }
  end

  def filters_param(value)
    return {} unless value.respond_to?(:permit)

    value.permit(Crm::AiAgents::EntryFilter::LISTS.index_with { [] }).to_h
  end
end
