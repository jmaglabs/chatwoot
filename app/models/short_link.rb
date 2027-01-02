# A short link: an ending on the address of the short links (ShortLinks) that opens a destination.
#
# The address is one for the whole installation, so an ending is of one account only and never
# changes. It stays taken after the link is deleted (ShortLinkRetiredSlug): what was printed or sent
# does not open the page of someone else later.
class ShortLink < ApplicationRecord
  logs_activity name: :label, ignore: %i[clicks_count last_clicked_at]

  MAX_PER_ACCOUNT = 5_000
  MAX_URL = ShortLinks::Destination::MAX_SIZE
  MAX_TITLE = 120
  MAX_TAG = 100
  # Random endings: no vowels, so they spell no word, and no character that looks like another.
  # No x either: between two digits, some text fonts draw it as a multiplication sign.
  SLUG_LETTERS = %w[2 3 4 5 6 7 8 9 b c d f g h j k m n p q r s t v w y z].freeze
  SLUG_SIZE = 7
  CUSTOM_SLUG = /\A[a-z0-9][a-z0-9_-]{1,48}[a-z0-9]\z/
  RESERVED_SLUGS = %w[admin api app assets auth cable favicon health login logout rails robots sitemap static super_admin www].freeze
  # Campaign tags (UTM): they go in the address of the destination, for the analytics tool of the site.
  TAGS = %i[utm_source utm_medium utm_campaign utm_term utm_content].freeze
  # Click ids that the ad platforms add to the address of the link: they go on to the destination.
  CLICK_IDS = %w[fbclid gclid gbraid wbraid msclkid ttclid twclid li_fat_id].freeze
  CLICK_ID = /\A[\w.~-]{1,512}\z/
  STATES = %w[on off expired].freeze

  belongs_to :account
  belongs_to :created_by, class_name: 'User', optional: true

  before_validation :tidy
  before_validation :set_slug, on: :create

  validates :title, length: { maximum: MAX_TITLE, message: ->(*) { error_text(:title_long, max: MAX_TITLE) } }
  TAGS.each { |tag| validates tag, length: { maximum: MAX_TAG, message: ->(*) { error_text(:tag_long, max: MAX_TAG) } } }
  validates :active, inclusion: { in: [true, false], message: ->(*) { error_text(:active_invalid) } }
  validate :destination_opens
  validate :slug_free, on: :create
  validate :slug_kept, on: :update
  validate :expiry_read
  validate :expiry_ahead, if: -> { expires_at.present? && expires_at_changed? }
  validate :account_limit, on: :create

  after_create :take_slug_back
  after_destroy :retire_slug
  after_destroy_commit :forget_clicks

  scope :recent_first, -> { order(created_at: :desc, id: :desc) }
  scope :most_clicked_first, -> { order(clicks_count: :desc, id: :desc) }
  scope :in_state, lambda { |state, now = Time.current|
    case state.to_s
    when 'on' then where(active: true).where('expires_at IS NULL OR expires_at > ?', now)
    when 'off' then where(active: false)
    when 'expired' then where(active: true).where(expires_at: ..now)
    else all
    end
  }
  scope :matching, lambda { |text|
    like = "%#{sanitize_sql_like(text.to_s.delete("\0").strip)}%"
    where('slug ILIKE :like OR title ILIKE :like OR destination_url ILIKE :like', like: like)
  }

  class << self
    def error_text(key, **)
      I18n.t("short_links.errors.#{key}", **)
    end

    # An ending is taken by a link of any account, or by a deleted link of another one.
    def slug_taken?(slug, account_id)
      exists?(slug: slug) || ShortLinkRetiredSlug.where(slug: slug).where.not(account_id: account_id).exists?
    end

    def random_slug
      10.times do
        slug = Array.new(SLUG_SIZE) { SLUG_LETTERS.sample(random: SecureRandom) }.join
        return slug unless exists?(slug: slug) || ShortLinkRetiredSlug.exists?(slug: slug)
      end
      raise ActiveRecord::RecordNotUnique, 'No free ending for a short link'
    end

    # A tag as the analytics tools read best: small letters, no accents, no spaces.
    def tag_value(text)
      value = ActiveSupport::Inflector.transliterate(text.to_s.strip, '').downcase
      value.gsub(/\s+/, '-').gsub(/[^a-z0-9_.-]/, '').gsub(/-{2,}/, '-').presence
    end

    # The endings of every link of the account stay taken when the account leaves.
    def retire_all(account_id)
      rows = where(account_id: account_id).pluck(:slug).map { |slug| { slug: slug, account_id: account_id } }
      rows.each_slice(1_000) { |slice| ShortLinkRetiredSlug.insert_all(slice) } # rubocop:disable Rails/SkipsModelValidations
    end
  end

  def label
    title.presence || slug
  end

  # The validity as the API receives it: a date in ISO 8601, or nothing. Never a guess.
  def expires_at=(value)
    @expiry_unread = false
    super(read_expiry(value))
  rescue ArgumentError
    @expiry_unread = true
    super(nil)
  end

  def short_url
    ShortLinks.url_for(slug)
  end

  def expired?(now = Time.current)
    expires_at.present? && expires_at <= now
  end

  def state
    return 'off' unless active

    expired? ? 'expired' : 'on'
  end

  # Opens for who has the address: on, not expired, and the account still in use.
  def open?
    state == 'on' && account.active? && !to_own_address?
  end

  def tags
    TAGS.index_with { |tag| self[tag] }.compact_blank.stringify_keys
  end

  # Where the link takes: the destination with the campaign tags, and the click ids of this
  # opening (`passed`, the parameters of the address that was opened). The rest of the destination
  # stays byte by byte as it was saved.
  def target_url(passed = {})
    added = tags.merge(click_ids(passed))
    return destination_url if added.empty?

    uri = URI.parse(destination_url)
    kept = uri.query.to_s.split('&').reject { |pair| added.key?(CGI.unescape(pair.split('=', 2).first.to_s)) }
    uri.query = (kept + added.map { |name, value| "#{name}=#{CGI.escape(value)}" }).join('&')
    uri.to_s
  end

  private

  def error(key, **)
    self.class.error_text(key, **)
  end

  # A time as it is, nothing for an empty text, and only ISO 8601 for any other text.
  def read_expiry(value)
    return value if value.nil? || value.acts_like?(:time)
    return nil if value.is_a?(String) && value.strip.empty?

    time = Time.zone.iso8601(value.is_a?(String) ? value.strip : nil)
    raise ArgumentError, 'year out of range' unless time.year.between?(1, 9_999)

    time
  end

  # A link never opens the address of the links itself, which can change after the link was saved.
  def to_own_address?
    ShortLinks.host?(URI.parse(destination_url).host)
  rescue URI::InvalidURIError
    true
  end

  # The click ids of an opening worth passing on: the known names, with a plain value.
  def click_ids(passed)
    CLICK_IDS.index_with { |name| passed[name] }.select { |_, value| value.is_a?(String) && value.match?(CLICK_ID) }
  end

  def tidy
    self.title = title.to_s.gsub(/[[:cntrl:]]+/, ' ').squish.presence unless far_over?(title, MAX_TITLE)
    self.destination_url = ShortLinks::Destination.clean(destination_url)
    TAGS.each { |tag| self[tag] = self.class.tag_value(self[tag]) unless far_over?(self[tag], MAX_TAG) }
  end

  # A text far beyond its limit stays as it came: it is refused, and no work is spent on it.
  def far_over?(text, max)
    text.to_s.length > max * 10
  end

  def set_slug
    custom = slug.to_s.strip.downcase
    @custom_slug = custom.present?
    self.slug = @custom_slug ? custom : self.class.random_slug
  end

  def destination_opens
    return errors.add(:destination_url, error(:destination_blank)) if destination_url.blank?
    return errors.add(:destination_url, error(:destination_long, max: MAX_URL)) if destination_url.length > MAX_URL

    uri = ShortLinks::Destination.uri(destination_url)
    return errors.add(:destination_url, error(:destination_invalid)) if uri.nil?

    errors.add(:destination_url, error(:destination_own)) if ShortLinks.host?(uri.host)
  end

  def slug_free
    if @custom_slug
      return errors.add(:slug, error(:slug_invalid)) unless slug.match?(CUSTOM_SLUG)
      return errors.add(:slug, error(:slug_reserved)) if RESERVED_SLUGS.include?(slug)
    end
    errors.add(:slug, error(:slug_taken)) if account_id && self.class.slug_taken?(slug, account_id)
  end

  def slug_kept
    errors.add(:slug, error(:slug_fixed)) if slug_changed?
  end

  def expiry_read
    errors.add(:expires_at, error(:expires_invalid)) if @expiry_unread
  end

  def expiry_ahead
    errors.add(:expires_at, error(:expires_past)) unless expires_at.future?
  end

  def account_limit
    return if account_id.nil? || self.class.where(account_id: account_id).count < MAX_PER_ACCOUNT

    errors.add(:base, error(:too_many, max: MAX_PER_ACCOUNT))
  end

  # The account uses again an ending of a link it had deleted.
  def take_slug_back
    ShortLinkRetiredSlug.where(slug: slug, account_id: account_id).delete_all
  end

  def retire_slug
    ShortLinkRetiredSlug.insert({ slug: slug, account_id: account_id }) # rubocop:disable Rails/SkipsModelValidations
  end

  # The openings leave after the link, in parts: there can be millions of them.
  def forget_clicks
    ShortLinks::ForgetClicksJob.perform_later('short_link_id', id)
  end
end
