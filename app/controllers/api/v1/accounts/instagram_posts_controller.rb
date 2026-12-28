# The posts of the page "Comentários". index reads what is kept here; sync and sync_comments read one page
# from the network (after: the cursor given by the one before) and keep it.
class Api::V1::Accounts::InstagramPostsController < Api::V1::Accounts::BaseController
  include InstagramCommentsAccess

  LIMIT = 50

  def index
    inboxes = comment_inboxes.includes(:channel).order(:name)
    inbox = params[:inbox_id].present? ? inboxes.find(params[:inbox_id]) : inboxes.first
    render json: {
      payload: inbox ? InstagramCommentPresenter.posts(inbox.instagram_posts.newest.limit(LIMIT)) : [],
      meta: { inbox_id: inbox&.id, awaiting_count: inbox ? inbox.instagram_comments.awaiting_reply.count : 0,
              inboxes: inboxes.map { |item| inbox_payload(item) } }
    }
  end

  def sync
    inbox = comment_inboxes.find(params[:inbox_id])
    posts, after = Instagram::Comments::Reader.new(inbox: inbox).posts(after: params[:after].presence)
    render json: { payload: InstagramCommentPresenter.posts(posts), meta: { after: after } }
  end

  def sync_comments
    post = InstagramPost.where(inbox_id: comment_inboxes.select(:id)).find(params[:id])
    after = Instagram::Comments::Reader.new(inbox: post.inbox).comments(post, after: params[:after].presence)
    render json: { meta: { after: after } }
  end

  private

  def inbox_payload(inbox)
    { id: inbox.id, name: InstagramCommentPresenter.inbox_name(inbox), username: inbox.channel.comments_api.account_name }
  end
end
