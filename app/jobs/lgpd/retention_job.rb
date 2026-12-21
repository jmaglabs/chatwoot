# Once a day: the automatic retention (LGPD) of each account that turned it on
# in Configurações > Privacidade (LGPD). One job per account.
class Lgpd::RetentionJob < ApplicationJob
  queue_as :scheduled_jobs

  def perform
    Account.where("accounts.settings ->> 'lgpd_retention_enabled' = 'true'").find_each do |account|
      Lgpd::RetentionAccountJob.perform_later(account.id)
    end
  end
end
