# Why a reading of the ad platform stopped (raised by the sources, handled by
# Crm::AdSpend::Sync):
#   limit          the platform asked to slow down: continue at `retry_at`
#   token_refused  expired or revoked: nothing works until a new one
#   access_lost    the token works, but cannot read this ad account
#   too_much_data  too many rows for one answer: ask for fewer days
#   not_ready      the installation still needs something at the platform
#   unavailable    network, timeout or an unexpected answer: try again later
#   filter_refused the platform did not take the filter of ad status
class Crm::AdSpend::Error < StandardError
  attr_reader :reason, :retry_at

  def initialize(reason, message = nil, retry_at: nil)
    @reason = reason
    @retry_at = retry_at
    super(message.to_s)
  end
end
