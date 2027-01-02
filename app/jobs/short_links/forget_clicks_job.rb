# The openings of a short link that was deleted, or of every link of an account that left, leave
# here, after it and in parts (ShortLinkClick.forget). When the time of one run is not enough,
# another run goes on.
class ShortLinks::ForgetClicksJob < ApplicationJob
  queue_as :low

  OWNERS = %w[short_link_id account_id].freeze

  def perform(owner, id)
    return unless OWNERS.include?(owner)

    self.class.perform_later(owner, id) unless ShortLinkClick.forget(ShortLinkClick.where(owner => id))
  end
end
