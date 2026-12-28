# Who uses the page "Comentários", of Instagram and of Facebook pages: the team of the inbox. Only administrators delete.
module InstagramCommentsAccess
  extend ActiveSupport::Concern
  include SocialInboxes

  included do
    before_action -> { require_permission!('attendance_view') }

    rescue_from Instagram::GraphClient::Error do |error|
      Instagram::Comments::ModerationService.new(comment: @comment).forget_if_gone if @comment && error.kind == :gone
      render json: { error: error.message, code: error.kind }, status: :unprocessable_entity
    end
  end
end
