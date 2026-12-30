# "Responder todos com IA" of the page "Comentários": what it would cost, the run going on and the confirmation that
# starts it. Only administrators: it spends AI and publishes in the name of the company.
class Api::V1::Accounts::InstagramCommentReplyAllController < Api::V1::Accounts::BaseController
  include InstagramCommentsAccess

  requires_account_module :ai_agents
  before_action :check_admin_authorization?
  before_action :set_replies

  def show
    render_state
  end

  # count: the replies the person saw and confirmed.
  def create
    return render_refusal('busy') if @replies.current
    return render_refusal('nothing') unless @replies.start!(params[:count].to_i)

    render_state
  end

  def destroy
    @replies.cancel!
    render_state
  end

  private

  def set_replies
    @replies = Instagram::Comments::ReplyAll.new(Current.account, inbox: social_inboxes.find(params[:inbox_id]))
  end

  def render_state
    render json: { estimate: @replies.estimate, run: Instagram::Comments::ReplyAll.payload(@replies.latest) }
  end

  def render_refusal(code)
    render json: { error: I18n.t("instagram_comment_agent.reply_all.#{code}"), code: code }, status: :unprocessable_entity
  end
end
