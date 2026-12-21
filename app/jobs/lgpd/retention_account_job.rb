# The automatic retention (LGPD) of one account. Checks again that it is on.
class Lgpd::RetentionAccountJob < ApplicationJob
  queue_as :low

  def perform(account_id)
    account = Account.find_by(id: account_id)
    return unless account&.active? && Lgpd::Retention.settings(account)[:enabled]

    Lgpd::Retention.new(account).run!
  end
end
