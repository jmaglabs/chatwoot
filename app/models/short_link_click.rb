# One opening of a short link, for the report. It says nothing about who opened it: no IP address,
# no browser name, no contact. Only the site it came from and the kind of device. Leaves after KEPT_FOR.
class ShortLinkClick < ApplicationRecord
  KEPT_FOR = 400.days
  DEVICES = %w[mobile desktop tablet other].freeze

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
end
