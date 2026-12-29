# Automatic stories: on these days, at these times (in the timezone of the account), a file of the "Biblioteca" goes out as a
# story. Social::Stories::RunRule does it.
class SocialStoryRule < ApplicationRecord
  logs_activity name: :name, ignore: %i[checked_at]

  NAME_MAX = 80
  MAX_TIMES = 24
  TIME = /\A([01]\d|2[0-3]):[0-5]\d\z/

  belongs_to :account
  belongs_to :created_by, class_name: 'User', optional: true
  belongs_to :file, class_name: 'SocialMediaFile', optional: true
  belongs_to :collection, class_name: 'SocialMediaCollection', optional: true
  has_many :rule_inboxes, class_name: 'SocialStoryRuleInbox', foreign_key: :rule_id, inverse_of: :rule, dependent: :delete_all
  has_many :inboxes, -> { order(:id) }, through: :rule_inboxes
  has_many :slots, class_name: 'SocialStorySlot', foreign_key: :rule_id, inverse_of: :rule, dependent: :delete_all
  has_many :publications, class_name: 'SocialPublication', foreign_key: :story_rule_id, inverse_of: :story_rule, dependent: :nullify

  normalizes :name, with: ->(name) { name.delete("\0").squish }
  normalizes :weekdays, with: ->(days) { days.compact.uniq.sort }
  normalizes :times, with: ->(times) { times.compact_blank.uniq.sort }
  normalizes :mentions, with: ->(names) { SocialPublication.clean_mentions(names) }

  validates :image_format, inclusion: { in: SocialPublication::STORY_FORMATS, message: ->(*) { I18n.t('social.publications.errors.page_outdated') } }
  validates :active, inclusion: { in: [true, false], message: ->(*) { I18n.t('social.publications.errors.page_outdated') } }
  validates_with Social::Stories::RuleCheck

  # The times that passed while it was off do not go out when it is turned on.
  before_save -> { self.checked_at = Time.current }, if: -> { new_record? || (active? && will_save_change_to_active?) }

  scope :active, -> { where(active: true) }
  scope :by_name, -> { order(arel_table[:name].lower, :id) }

  # After `from`, up to `to`.
  def times_between(from, to)
    zone = SocialPresenter.timezone(account)
    days = (from.in_time_zone(zone).to_date..to.in_time_zone(zone).to_date).select { |day| weekdays.include?(day.wday) }
    days.flat_map { |day| times.map { |time| zone.parse("#{day} #{time}") } }.select { |time| time > from && time <= to }
  end

  def next_time
    times_between(Time.current, 8.days.from_now).min if active?
  end
end
