# What the actions on the answer of one Google review have in common. A refusal comes with the
# review as it is now, or null when it left Google. Without it while another answer is on its
# way: what is saved then is not how it ends.
module GoogleBusinessReviewAnswer
  extend ActiveSupport::Concern

  included do
    account_system :social

    rescue_from GoogleBusiness::Error do |error|
      body = { message: error.message, code: error.reason }
      body[:review] = (payload(@review.reload) unless @review.destroyed?) unless error.reason == :reply_busy
      render json: body, status: :unprocessable_entity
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
