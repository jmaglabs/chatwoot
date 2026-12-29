# What the actions on the answer of one Google review have in common. A refusal comes with the
# review as it is now, or null when it left Google.
module GoogleBusinessReviewAnswer
  extend ActiveSupport::Concern

  included do
    rescue_from GoogleBusiness::Error do |error|
      now = payload(@review.reload) unless @review.destroyed?
      render json: { message: error.message, code: error.reason, review: now }, status: :unprocessable_entity
    end
  end

  private

  def fetch_review
    @review = GoogleBusinessReview.shown.where(account_id: Current.account.id).find(params[:google_business_review_id])
  end

  def review_reply
    GoogleBusiness::ReviewReply.new(@review, user: Current.user, version: params[:version])
  end

  def payload(review)
    GoogleBusinessReviewPresenter.new(review).payload
  end
end
