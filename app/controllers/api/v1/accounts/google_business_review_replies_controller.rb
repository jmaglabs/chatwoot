# The public answer to a Google review (GoogleBusiness::ReviewReply).
# `version` is the one of the review on the screen.
#
# POST   .../google_business_reviews/:id/reply { text:, version: }
# PATCH  .../google_business_reviews/:id/reply { text:, version: }  administrators only
# DELETE .../google_business_reviews/:id/reply { version: }         administrators only
#
# A refusal comes with the review as it is now, or null when it left Google.
class Api::V1::Accounts::GoogleBusinessReviewRepliesController < Api::V1::Accounts::BaseController
  include GoogleBusinessReviewAnswer

  before_action -> { require_permission!('attendance_view') }
  before_action -> { require_permission!('conversation_reply') }, only: [:create]
  before_action :check_admin_authorization?, only: [:update, :destroy]
  before_action :fetch_review

  def create
    render json: payload(review_reply.publish(params[:text]))
  end

  def update
    render json: payload(review_reply.edit(params[:text]))
  end

  def destroy
    render json: payload(review_reply.remove)
  end
end
