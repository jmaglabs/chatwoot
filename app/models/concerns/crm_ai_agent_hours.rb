# When a CrmAiAgent answers and which new conversations it takes.
#
# schedule and closed_on_holidays: see Crm::AiAgents::Schedule. Outside its hours
# the answer waits for the opening (Crm::AiAgents::OutOfHours).
# filters: see Crm::AiAgents::EntryFilter.
module CrmAiAgentHours
  extend ActiveSupport::Concern

  MAX_OUT_OF_HOURS_MESSAGE = 1_000

  included do
    validates :out_of_hours_message, length: { maximum: MAX_OUT_OF_HOURS_MESSAGE, message: ->(*) { error_text(:out_of_hours_message_long) } }
    validate :schedule_valid
    validate :filters_in_account, if: :will_save_change_to_filters?

    before_validation :normalize_schedule_and_filters
  end

  def hours
    Crm::AiAgents::Schedule.new(self)
  end

  private

  def normalize_schedule_and_filters
    @schedule_given = will_save_change_to_schedule? ? schedule : nil
    self.schedule = schedule.blank? ? nil : Crm::AiAgents::Schedule.normalize(schedule)
    self.closed_on_holidays = closed_on_holidays.present?
    self.out_of_hours_message = out_of_hours_message.to_s.strip.presence
    self.filters = Crm::AiAgents::EntryFilter.normalize(filters)
  end

  # Checked when it changes; one saved before that cannot be read means always.
  # Empty means always too, but a week with every day closed is refused.
  def schedule_valid
    return if @schedule_given.blank? || Crm::AiAgents::Schedule.valid?(schedule)

    closed = schedule.is_a?(Array) && schedule.none?
    errors.add(:schedule, self.class.error_text(closed ? :schedule_blank : :schedule_invalid))
  end

  def filters_in_account
    labels = filter_items('labels')
    funnel_ids = filter_items('funnel_ids')
    return if Label.where(account_id: account_id, title: labels).count == labels.size &&
              CrmFunnel.where(account_id: account_id, id: funnel_ids).count == funnel_ids.size

    errors.add(:filters, self.class.error_text(:filters_invalid))
  end

  def filter_items(kind)
    (Array(filters["include_#{kind}"]) + Array(filters["exclude_#{kind}"])).uniq
  end
end
