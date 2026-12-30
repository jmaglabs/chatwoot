# What a profile shows on Google now, read there every time: also what was posted in the app of Google. Administrators only.
# To post, see Social::PublicationsController.
#
# GET .../google_business_profiles/:google_business_profile_id/posts { page_token: } -> { payload:, meta: { next_page_token: } }
class Api::V1::Accounts::GoogleBusinessPostsController < Api::V1::Accounts::BaseController
  include GoogleBusinessProfileCall

  PER_PAGE = 20

  def index
    page = google.posts(@google_profile.google_path, page_token: params[:page_token].presence, page_size: PER_PAGE)
    posts = Array(page['localPosts']).grep(Hash).map { |post| GoogleBusinessPostPresenter.new(post).payload }
    render json: { payload: posts, meta: { next_page_token: page['nextPageToken'].presence } }
  end
end
