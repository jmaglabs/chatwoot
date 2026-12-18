# Runs daily (config/schedule.yml). Checks the token of every account that has
# one saved, so a token that expired or lost a permission shows on the Meta
# page before events start failing, and the admins of an account that sends
# events get an e-mail (MetaCapi::Alert). Reads only; sends no event.
class MetaCapi::TokenCheckJob < ApplicationJob
  queue_as :low

  def perform
    CrmMetaConnection.where.not(access_token: nil).find_each do |connection|
      next unless MetaCapi::Gate.module_on?(connection.account) || reads_ads?(connection.account)

      outcome = MetaCapi::TokenCheck.new(connection).perform
      alert(connection, outcome)
    rescue StandardError => e
      Rails.logger.warn("[MetaCapi] token check failed for account #{connection.account_id} (#{e.class.name})")
    end
  end

  private

  def reads_ads?(account)
    AccountModules.enabled?(account, 'crm_ads') && CrmAdAccount.on_platform('meta').enabled.exists?(account_id: account.id)
  end

  # Only accounts that send events get the e-mail; the Meta page shows the token status anyway.
  def alert(connection, outcome)
    return unless connection.enabled? && %w[invalid missing_permission].include?(outcome&.status)

    MetaCapi::Alert.notify(connection, 'token_invalid', outcome.message)
  end
end
