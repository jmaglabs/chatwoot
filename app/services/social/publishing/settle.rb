# Closes a publication once every network has its result, and tells the administrators when it failed.
class Social::Publishing::Settle
  pattr_initialize :publication

  def perform
    return if !publication.settle! || warned_before?

    AdministratorNotifications::SocialMailer.with(account: publication.account).publication_failed(publication).deliver_later
  end

  private

  # An automatic story goes out many times a day: once, and not again while the rule goes on failing for the same reason.
  def warned_before?
    return false if publication.story_rule.nil?

    settled = publication.story_rule.publications.where(id: ...publication.id, status: [SocialPublication::PUBLISHED, SocialPublication::FAILED])
    before = settled.order(:id).last
    before.present? && before.failed? && results(before) == results(publication)
  end

  def results(sent)
    sent.targets.pluck(:inbox_id, :error_kind).to_set
  end
end
