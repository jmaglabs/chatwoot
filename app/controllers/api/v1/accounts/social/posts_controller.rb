# What is already on Instagram and on Facebook, for the page "Publicações": index reads what is kept here (InstagramPost)
# and sync reads one page of an inbox from the network (after: the cursor given by the one before) and keeps it.
class Api::V1::Accounts::Social::PostsController < Api::V1::Accounts::BaseController
  include SocialAccess

  PER_PAGE = 24
  PER_MONTH = 500

  def index
    posts = InstagramPost.where(inbox_id: chosen_inboxes.select(:id)).where.not(posted_at: nil)
                         .includes(inbox: { channel: {}, account: :facebook_pages })
    posts = month ? posts.where(posted_at: month).newest.limit(PER_MONTH) : posts.newest.page(params[:page]).per(PER_PAGE)
    render json: { payload: posts.map { |post| SocialPresenter.post(post) }, meta: { next_page: (posts.next_page unless month), **page_meta } }
  end

  def sync
    posts, after = Instagram::Comments::Reader.new(inbox: social_inboxes.find(params[:inbox_id])).posts(after: params[:after].presence)
    render json: { payload: posts.map { |post| SocialPresenter.post(post) }, meta: { after: after } }
  end

  private

  def chosen_inboxes
    params[:inbox_id].present? ? social_inboxes.where(id: params[:inbox_id]) : social_inboxes
  end

  # One that does not exist shows the page as a list.
  def month
    SocialPresenter.month(Current.account, params[:month])
  end
end
