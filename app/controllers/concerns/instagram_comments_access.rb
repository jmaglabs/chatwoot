# Who uses the page "Comentários", of Instagram (and of Facebook pages, when they read comments): the team of the inbox.
# Only administrators delete.
module InstagramCommentsAccess
  extend ActiveSupport::Concern

  included do
    before_action :ensure_comments_module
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

  # Any of them opens the page; each one shows only its inboxes.
  def ensure_comments_module
    facebook_comments? || ensure_account_module!('channel_instagram')
  end

  def comment_inboxes
    inboxes = Current.user.assigned_inboxes
    inboxes.where(id: instagram_inboxes(inboxes)).or(inboxes.where(id: facebook_inboxes(inboxes)))
  end

  # The unified login is the one that asks for the permission to read and answer comments.
  def instagram_inboxes(inboxes)
    return Inbox.none unless AccountModules.enabled?(Current.account, 'channel_instagram')

    unified = Channel::Instagram.unified_login.where(account_id: Current.account.id)
    inboxes.where(channel_type: 'Channel::Instagram', channel_id: unified.select(:id)).select(:id)
  end

  def facebook_inboxes(inboxes)
    return Inbox.none unless facebook_comments?

    inboxes.where(channel_type: 'Channel::FacebookPage').select(:id)
  end

  def facebook_comments?
    Channel::FacebookPage::READS_COMMENTS && AccountModules.enabled?(Current.account, 'channel_facebook')
  end
end
