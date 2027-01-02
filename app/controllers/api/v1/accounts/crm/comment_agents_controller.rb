# The comment agent of the account (the Relacionamento of the Equipe de IA): its settings and a test that writes a reply
# without publishing anything.
class Api::V1::Accounts::Crm::CommentAgentsController < Api::V1::Accounts::Crm::BaseController
  TEST_LENGTH = 1_000

  # The agent only works on the social media.
  account_system :social
  requires_account_module :ai_agents
  before_action -> { authorize CrmAiAgent, :update? }
  before_action :set_agent

  def show
    render_agent
  end

  def update
    @agent.update!(agent_params)
    render_agent
  end

  # With what is on the screen, saved or not. It calls the AI of the account.
  def test
    text = params[:text].to_s.strip
    return render_blank if text.blank?

    @agent.assign_attributes(agent_params)
    @agent.validate!
    render json: { payload: test_payload(text.truncate(TEST_LENGTH)) }
  end

  private

  def render_blank
    render json: { message: I18n.t('instagram_comment_agent.reply_all.blank_message') }, status: :unprocessable_entity
  end

  def set_agent
    @agent = InstagramCommentAgent.for(Current.account)
  end

  def agent_params
    params.permit(:enabled, :instructions, :knowledge_scope, team_topics: [], knowledge_item_ids: [], knowledge_file_ids: [])
  end

  def render_agent
    main_ai = Crm::Ai::AccountProvider.without_agent(Current.account)
    render json: {
      payload: {
        **@agent.slice(:enabled, :instructions, :team_topics, :knowledge_scope, :knowledge_item_ids, :knowledge_file_ids).symbolize_keys,
        model: main_ai.model, problem: GoogleBusiness::AiStatus.new(Current.account).problem
      }
    }
  end

  def test_payload(text)
    answer = Instagram::Comments::AgentReply.new(@agent, unanswered: [text], network: 'Instagram').perform
    # When the AI itself did not answer, the reason is the problem, not the comment.
    return { problem: answer.result.problem } if answer.result

    { reply: answer.reply, note: (I18n.t("instagram_comment_agent.notes.#{answer.note}") if answer.note) }
  end
end
