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

  def page_meta
    { timezone: timezone.tzinfo.name, inboxes: inboxes.map { |inbox| SocialPresenter.inbox(inbox) } }
  end

  def inboxes
    @inboxes ||= social_inboxes.includes(:channel).order(:name).to_a
  end

  def chosen_inboxes
    params[:inbox_id].present? ? social_inboxes.where(id: params[:inbox_id]) : social_inboxes
  end

  def timezone
    ActiveSupport::TimeZone[CrmGoal.timezone_for(Current.account)]
  end

  # month: '2026-12', in the timezone of the account. One that does not exist shows the page as a list.
  def month
    year, number = params[:month].to_s.match(/\A(\d{4})-(\d{2})\z/)&.captures&.map(&:to_i)
    timezone.local(year, number).all_month if year && number.between?(1, 12)
  end
end
