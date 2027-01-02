# Every four hours (config/schedule.yml): reads each profile of Instagram and each page of Facebook that the accounts
# use in the social networks, one after the other (Social::ReadProfileJob).
class Social::ReadProfilesJob < ApplicationJob
  queue_as :low

  SPREAD = 2.seconds

  def perform
    inboxes.order(:id).pluck(:id).each_with_index { |id, index| Social::ReadProfileJob.set(wait: index * SPREAD).perform_later(id) }
  end

  private

  # The module of each network is checked by the job of the inbox, with its account.
  def inboxes
    instagram = Inbox.where(channel_type: 'Channel::Instagram', channel_id: Channel::Instagram.unified_login.select(:id))
    Inbox.where(channel_type: 'Channel::FacebookPage').or(instagram).where(account_id: Account.active.select(:id))
  end
end
