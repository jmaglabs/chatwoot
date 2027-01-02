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

  # Counts the opening (`visit`, a ShortLinks::Visit) and says whether the link opens for it.
  # What is not a person opening is not counted, and uses none of the clicks of a limit.
  #
  # true:  the link opens. Without a limit, a count that fails never stops it from opening.
  # false: the link has a limit of clicks, and this one came after the last of them.
  # nil:   the link has a limit, and nobody knows whether this click fits: it could not be counted.
  def self.record(link, visit)
    return true unless visit.counts?

    now = Time.current
    counted = add_to_total(link, now)
    add_to_report(link, visit, now) if counted
    counted
  end

  # The click in the total of the link, which is also where its limit is checked.
  def self.add_to_total(link, now)
    ShortLink.take_click(link.id, now)
  rescue StandardError => e
    Rails.logger.warn("Short link click not counted (#{e.class.name})")
    link.max_clicks.nil? || nil
  end

  # The row of the report. The click is already counted: a failure here only leaves it out of there.
  def self.add_to_report(link, visit, now)
    create!(short_link_id: link.id, account_id: link.account_id, referrer_host: visit.referrer_host, device: visit.device, created_at: now)
  rescue StandardError => e
    Rails.logger.warn("Short link click left out of the report (#{e.class.name})")
  end

  private_class_method :add_to_total, :add_to_report

  # Deletes the openings of `scope` in parts, for at most `budget`. Says whether it got to the end.
  def self.forget(scope, budget: 5.minutes)
    stop_at = Process.clock_gettime(Process::CLOCK_MONOTONIC) + budget.to_f
    loop do
      return true if scope.limit(FORGET_BATCH).delete_all < FORGET_BATCH
      return false if Process.clock_gettime(Process::CLOCK_MONOTONIC) >= stop_at
    end
  end
end
