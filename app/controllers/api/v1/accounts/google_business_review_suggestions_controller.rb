# What the AI wrote for a Google review, waiting for a person of the team.
#
# PATCH  .../google_business_reviews/:id/suggestion { text:, version: } -> approves: publishes
#        this text, edited or not (GoogleBusiness::ReviewReply)
# DELETE .../google_business_reviews/:id/suggestion -> refuses: nothing goes to Google
class Api::V1::Accounts::GoogleBusinessReviewSuggestionsController < Api::V1::Accounts::BaseController
  include GoogleBusinessReviewAnswer

  before_action -> { require_permission!('attendance_view') }
  before_action -> { require_permission!('conversation_reply') }
  before_action :fetch_review

  def update
    render json: payload(review_reply.publish(params[:text], as: 'approved'))
  end

  def destroy
    raise GoogleBusiness::Error, :suggestion_decided unless @review.suggestion&.refuse!(Current.user)

    GoogleBusinessReview.broadcast(Current.account)
    render json: payload(@review.reload)
  end
end
