# Runs daily (config/schedule.yml). Checks the token of every account that has
# one saved, so a token that expired or lost a permission shows on the Meta
# page before events start failing. Reads only; sends no event.
class MetaCapi::TokenCheckJob < ApplicationJob
  queue_as :low

  def perform
    CrmMetaConnection.where.not(access_token: nil).find_each do |connection|
      next unless MetaCapi::Gate.module_on?(connection.account)

      MetaCapi::TokenCheck.new(connection).perform
    rescue StandardError => e
      Rails.logger.warn("[MetaCapi] token check failed for account #{connection.account_id} (#{e.class.name})")
    end
  end
end
