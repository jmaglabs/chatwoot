# The comments of the page "Comentários", in threads, and what the team does with each one.
# Filters: inbox_id, post_id, filter (awaiting, needs_you, suggested or hidden) and page.
class Api::V1::Accounts::InstagramCommentsController < Api::V1::Accounts::BaseController
  include InstagramCommentsAccess

  PER_PAGE = 25

  before_action -> { require_permission!('conversation_reply') },
                only: [:reply, :private_reply, :approve_suggestion, :discard_suggestion, :hide, :unhide]
  before_action :check_admin_authorization?, only: [:destroy]
  before_action :set_comment, except: [:index]

  rescue_from Instagram::Comments::Refused do |error|
    render json: { error: error.message, code: error.reason, conversation_id: error.conversation&.display_id }, status: :unprocessable_entity
  end

  def index
    threads = filtered_threads.includes(*InstagramCommentPresenter::INCLUDES).order(last_activity_at: :desc, id: :desc)
                              .page(params[:page]).per(PER_PAGE).without_count
    render json: { payload: InstagramCommentPresenter.threads(threads), meta: { next_page: threads.next_page } }
  end

  def reply
    Instagram::Comments::ReplyService.new(comment: @comment, user: Current.user).perform(params[:text])
    render_thread
  end

  def private_reply
    Instagram::Comments::PrivateReplyService.new(comment: @comment, user: Current.user).perform(params[:text])
    render_thread
  end

  def approve_suggestion
    Instagram::Comments::SuggestionService.new(comment: @comment, user: Current.user).approve(params[:text])
    render_thread
  end

  def discard_suggestion
    Instagram::Comments::SuggestionService.new(comment: @comment, user: Current.user).discard
    render_thread
  end

  def hide
    Instagram::Comments::ModerationService.new(comment: @comment).hide(true)
    log('hide')
    render_thread
  end

  def unhide
    Instagram::Comments::ModerationService.new(comment: @comment).hide(false)
    log('unhide')
    render_thread
  end

  def destroy
    Instagram::Comments::ModerationService.new(comment: @comment).destroy
    log('destroy')
    head :no_content
  end

  private

  def log(action)
    AuditLogs::Recorder.comment_moderated(@comment, audit_actor, request.remote_ip, action: action)
  end

  def comments
    InstagramComment.kept.where(inbox_id: social_inboxes.select(:id))
  end

  def filtered_threads
    comments_in_view = comments.where(inbox_id: params[:inbox_id])
    comments_in_view = comments_in_view.where(instagram_post_id: params[:post_id]) if params[:post_id].present?
    case params[:filter]
    when 'awaiting' then comments_in_view.threads_with(comments_in_view.awaiting_reply)
    when 'needs_you' then comments_in_view.threads_with(comments_in_view.needs_person)
    when 'suggested' then comments_in_view.where(id: InstagramCommentAutomationRun.to_approve.select(:instagram_comment_id))
    when 'hidden' then comments_in_view.threads_with(comments_in_view.where(hidden: true))
    else comments_in_view.top_level
    end
  end

  def set_comment
    @comment = comments.find(params[:id])
  end

  def render_thread
    root = comments.where(inbox_id: @comment.inbox_id, external_id: @comment.thread_external_id)
                   .includes(*InstagramCommentPresenter::INCLUDES)
    render json: InstagramCommentPresenter.threads(root).first
  end
end
