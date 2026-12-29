# The public answer to a Google review (GoogleBusiness::ReviewReply).
# `version` is the one of the review on the screen.
#
# POST   .../google_business_reviews/:id/reply { text:, version: }
# PATCH  .../google_business_reviews/:id/reply { text:, version: }  administrators only
# DELETE .../google_business_reviews/:id/reply { version: }         administrators only
#
# A refusal comes with the review as it is now, or null when it left Google.
class Api::V1::Accounts::GoogleBusinessReviewRepliesController < Api::V1::Accounts::BaseController
  before_action -> { require_permission!('attendance_view') }
  before_action -> { require_permission!('conversation_reply') }, only: [:create]
  before_action :check_admin_authorization?, only: [:update, :destroy]
  before_action :fetch_review

  rescue_from GoogleBusiness::Error do |error|
    now = payload(@review.reload) unless @review.destroyed?
    render json: { message: error.message, code: error.reason, review: now }, status: :unprocessable_entity
  end

  def create
    render json: payload(service.publish(params[:text]))
  end

  def update
    render json: payload(service.edit(params[:text]))
  end

  def destroy
    render json: payload(service.remove)
  end

  private

  def fetch_review
    @review = GoogleBusinessReview.shown.where(account_id: Current.account.id).find(params[:google_business_review_id])
  end

  def service
    GoogleBusiness::ReviewReply.new(@review, user: Current.user, version: params[:version])
  end

  def payload(review)
    GoogleBusinessReviewPresenter.new(review).payload
  end
end
