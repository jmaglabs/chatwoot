# Reads one profile (Social::ProfileReading). An inbox that must be connected again is left alone until somebody does
# it, and so is one whose network was turned off for the account.
class Social::ReadProfileJob < ApplicationJob
  queue_as :low

  def perform(inbox_id)
    inbox = Inbox.find_by(id: inbox_id)
    return unless inbox&.channel && SocialInboxes.of(Inbox.where(id: inbox.id), inbox.account).exists?
    return if inbox.channel.reauthorization_required?

    Social::ProfileReading.new(inbox).perform
  end
end
