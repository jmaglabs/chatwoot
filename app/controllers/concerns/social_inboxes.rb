# The inboxes of the social networks the person works with: Instagram by the unified login (the one that asks for the
# permissions of comments and posts) and pages of Facebook.
module SocialInboxes
  extend ActiveSupport::Concern

  included do
    before_action :ensure_social_module
    before_action :ensure_person
  end

  private

  def ensure_person
    raise Pundit::NotAuthorizedError unless Current.user.is_a?(User)
  end

  # Any of them opens the page; each one shows only its inboxes.
  def ensure_social_module
    AccountModules.enabled?(Current.account, 'channel_facebook') || ensure_account_module!('channel_instagram')
  end

  def social_inboxes
    inboxes = Current.user.assigned_inboxes
    inboxes.where(id: instagram_inboxes(inboxes)).or(inboxes.where(id: facebook_inboxes(inboxes)))
  end

  def instagram_inboxes(inboxes)
    return Inbox.none unless AccountModules.enabled?(Current.account, 'channel_instagram')

    unified = Channel::Instagram.unified_login.where(account_id: Current.account.id)
    inboxes.where(channel_type: 'Channel::Instagram', channel_id: unified.select(:id)).select(:id)
  end

  def facebook_inboxes(inboxes)
    return Inbox.none unless AccountModules.enabled?(Current.account, 'channel_facebook')

    inboxes.where(channel_type: 'Channel::FacebookPage').select(:id)
  end
end
