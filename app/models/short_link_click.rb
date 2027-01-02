# One opening of a short link, for the report. It says nothing about who opened it: no IP address,
# no browser name, no contact. Only the site it came from and the kind of device. Leaves after KEPT_FOR.
#
# There can be millions of them for one link, so they never leave in one command: the link and the
# account are deleted at once, and their openings leave after them, in parts (`forget`). That is why
# the table has no foreign key to the links.
class ShortLinkClick < ApplicationRecord
  KEPT_FOR = 400.days
  DEVICES = %w[mobile desktop tablet other].freeze
  FORGET_BATCH = 5_000

  belongs_to :short_link

  # Counts the opening (`visit`, a ShortLinks::Visit). Never stops the link from opening.
  def self.record(link, visit)
    return unless visit.counts?

    now = Time.current
    create!(short_link_id: link.id, account_id: link.account_id, referrer_host: visit.referrer_host, device: visit.device, created_at: now)
    ShortLink.where(id: link.id).update_all(['clicks_count = clicks_count + 1, last_clicked_at = ?', now]) # rubocop:disable Rails/SkipsModelValidations
  rescue StandardError => e
    Rails.logger.warn("Short link click not counted (#{e.class.name})")
    nil
  end

  # Deletes the openings of `scope` in parts, for at most `budget`. Says whether it got to the end.
  def self.forget(scope, budget: 5.minutes)
    stop_at = Process.clock_gettime(Process::CLOCK_MONOTONIC) + budget.to_f
    loop do
      return true if scope.limit(FORGET_BATCH).delete_all < FORGET_BATCH
      return false if Process.clock_gettime(Process::CLOCK_MONOTONIC) >= stop_at
    end
  end
end
