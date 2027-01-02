# The reviews of the Google Business profiles of the account, from the last
# reading (GoogleBusiness::ReviewSync).
#
# GET  .../google_business_reviews         filters: profile_id, rating (1 to 5 or negative),
#                                          status (suggested, awaiting, replied or rejected) and page
# GET  .../google_business_reviews/summary -> the counters of the menu
# POST .../google_business_reviews/sync    -> reads everything again. Administrators only
class Api::V1::Accounts::GoogleBusinessReviewsController < Api::V1::Accounts::BaseController
  PER_PAGE = 25
  # The database refuses a page number without end.
  MAX_PAGE = 10_000
  STATUSES = { 'suggested' => :with_pending_suggestion, 'awaiting' => :awaiting_reply, 'replied' => :replied, 'rejected' => :rejected }.freeze

  account_system :social
  before_action -> { require_permission!('attendance_view') }, only: [:index, :summary]
  before_action :check_admin_authorization?, only: [:sync]

  def index
    page = filtered.includes(*GoogleBusinessReviewPresenter::INCLUDES).order(review_updated_at: :desc, id: :desc)
                   .page(params[:page].to_s.to_i.clamp(1, MAX_PAGE)).per(PER_PAGE).without_count
    render json: {
      payload: page.map { |review| GoogleBusinessReviewPresenter.new(review).payload },
      meta: { next_page: page.next_page, profiles: profiles.order(:title).map { |profile| GoogleBusinessReviewPresenter.profile(profile) },
              lost_profiles: lost_profiles, ai: ai }
    }
  end

  def summary
    awaiting = reviews.awaiting_reply
    render json: { available: profiles.exists?, awaiting: awaiting.count, negative_awaiting: awaiting.negative.count }
  end

  def sync
    logins = GoogleBusinessConnection.where(account_id: Current.account.id).order(:id)
    working = logins.where(token_status: 'ok').pluck(:id)
    if working.empty?
      message = logins.first&.token_error || I18n.t('google_business.errors.token_required')
      return render json: { message: message }, status: :unprocessable_entity
    end

    working.each { |id| GoogleBusiness::SyncReviewsJob.perform_later(id, full: true) }
    head :accepted
  end

  private

  def profiles
    GoogleBusinessProfile.reachable.where(account_id: Current.account.id)
  end

  # The ones whose reviews are hidden until somebody connects again.
  def lost_profiles
    GoogleBusinessProfile.where(account_id: Current.account.id).where.not(lost_at: nil).order(:title)
                         .map { |profile| profile.slice(:id, :title) }
  end

  # What the AI left for the team, and why it is not writing when it should.
  def ai
    active = profiles.with_ai.exists?
    { active: active, waiting: reviews.with_pending_suggestion.count, problem: (GoogleBusiness::AiStatus.new(Current.account).problem if active) }
  end

  def reviews
    GoogleBusinessReview.shown.where(account_id: Current.account.id)
  end

  def filtered
    scope = reviews
    scope = scope.where(google_business_profile_id: params[:profile_id]) if params[:profile_id].present?
    scope = with_rating(scope) if params[:rating].present?
    STATUSES.key?(params[:status]) ? scope.public_send(STATUSES[params[:status]]) : scope
  end

  def with_rating(scope)
    params[:rating] == 'negative' ? scope.negative : scope.where(rating: params[:rating])
  end
end
