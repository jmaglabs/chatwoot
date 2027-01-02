# The old Google reviews without an answer (GoogleBusiness::SuggestionBacklog).
# Administrators only: it spends the AI of the account.
#
# GET    .../google_business_reviews/backlog { profile_id: } -> { estimate:, run: }
# POST   .../google_business_reviews/backlog { profile_id:, count: } -> has the AI write for at
#        most `count` reviews, the number the person confirmed. Publishes nothing
# DELETE .../google_business_reviews/backlog -> stops
class Api::V1::Accounts::GoogleBusinessReviewBacklogsController < Api::V1::Accounts::BaseController
  account_system :social
  before_action :check_admin_authorization?

  def show
    render_backlog
  end

  def create
    return render_error(:busy) if backlog.current
    return render_error(:nothing) if backlog.start!(params[:count].to_i).nil?

    render_backlog
  end

  def destroy
    backlog.cancel!
    render_backlog
  end

  private

  def backlog
    @backlog ||= GoogleBusiness::SuggestionBacklog.new(Current.account, profile_id: params[:profile_id])
  end

  def render_backlog
    render json: { estimate: backlog.estimate, run: GoogleBusiness::SuggestionBacklog.payload(backlog.latest) }
  end

  def render_error(reason)
    render json: { message: I18n.t("google_business.backlog.#{reason}") }, status: :unprocessable_entity
  end
end
