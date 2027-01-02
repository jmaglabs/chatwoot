# The inboxes of the social networks the person works with: Instagram by the unified login (the one that asks for the
# permissions of comments and posts) and pages of Facebook.
module SocialInboxes
  extend ActiveSupport::Concern

  included do
    account_system :social
    before_action :ensure_social_module
    before_action :ensure_person
  end

  # Of these inboxes, the ones of the social networks whose module is on.
  def self.of(inboxes, account)
    inboxes.where(id: instagram(inboxes, account)).or(inboxes.where(id: facebook(inboxes, account)))
  end

  def self.instagram(inboxes, account)
    return Inbox.none unless AccountModules.enabled?(account, 'channel_instagram')

    unified = Channel::Instagram.unified_login.where(account_id: account.id)
    inboxes.where(channel_type: 'Channel::Instagram', channel_id: unified.select(:id)).select(:id)
  end

  def self.facebook(inboxes, account)
    return Inbox.none unless AccountModules.enabled?(account, 'channel_facebook')

    inboxes.where(channel_type: 'Channel::FacebookPage').select(:id)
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
    SocialInboxes.of(Current.user.assigned_inboxes, Current.account)
  end
end
