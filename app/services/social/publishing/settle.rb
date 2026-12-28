# Closes a publication once every network has its result, and tells the administrators when it failed.
class Social::Publishing::Settle
  pattr_initialize :publication

  def perform
    return unless publication.settle!

    AdministratorNotifications::SocialMailer.with(account: publication.account).publication_failed(publication).deliver_later
  end
end
