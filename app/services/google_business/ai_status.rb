# Whether the AI of the account can write answers to reviews now, for the screen and for the jobs.
class GoogleBusiness::AiStatus
  # After the provider refused every key, the automatic work waits this long before it asks again.
  # A new key counts at once.
  RETRY_AFTER = 6.hours

  pattr_initialize :account

  # Why it cannot (a code of Crm::Ai::Client or Crm::Ai::Errors), or nil.
  def problem
    return @problem if defined?(@problem)

    @problem = blocked || refused.first&.last_error_code
  end

  # Nothing would come out of a call now.
  def wait?
    blocked.present? || (refused.any? && refused.all? { |key| key.last_error_at > RETRY_AFTER.ago })
  end

  private

  def client
    @client ||= Crm::Ai::Client.new(account: account, feature: GoogleBusiness::ReplyWriter::FEATURE)
  end

  def blocked
    @blocked ||= client.blocked_reason&.to_s
  end

  # The keys the call would use, when the provider refused all of them the last time.
  def refused
    @refused ||= begin
      keys = Crm::Ai::AccountChain.new(account).candidates(client.provider).filter_map(&:key)
      keys.all?(&:last_error_at) ? keys : []
    end
  end
end
