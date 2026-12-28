# Who uses the page "Comentários do Instagram": the team of the inbox. Only administrators delete.
module InstagramCommentsAccess
  extend ActiveSupport::Concern

  included do
    requires_account_module :channel_instagram
    before_action :ensure_person
    before_action -> { require_permission!('attendance_view') }

    rescue_from Instagram::GraphClient::Error do |error|
      Instagram::Comments::ModerationService.new(comment: @comment).forget_if_gone if @comment && error.kind == :gone
      render json: { error: error.message, code: error.kind }, status: :unprocessable_entity
    end
  end

  private

  def ensure_person
    raise Pundit::NotAuthorizedError unless Current.user.is_a?(User)
  end

  # The unified login is the one that asks for the permission to read and answer comments.
  def comment_inboxes
    unified = Channel::Instagram.unified_login.where(account_id: Current.account.id)
    Current.user.assigned_inboxes.where(channel_type: 'Channel::Instagram', channel_id: unified.select(:id))
  end
end
