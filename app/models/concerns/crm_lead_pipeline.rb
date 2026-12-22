# Situation and temperature of a lead. Every change goes through change_status!
# or change_temperature!, which also write the history (CrmLeadChange).
#
#   mark.change_status!('contacted', user: user)
#   mark.change_status!('lost', user: user, lost_reason: 'other', lost_reason_text: 'Mudou de cidade')
#   mark.change_status!('customer', user: user, task: card)   # done by a card, undone with it
#   mark.change_temperature!('hot', user: user)               # nil clears it
#   mark.change_temperature!('warm', reason: 'auto_cooling')  # set by the system (Crm::Leads::Temperature)
module CrmLeadPipeline
  extend ActiveSupport::Concern

  OPEN_STATUSES = %w[new contacted qualified].freeze
  STATUSES = (OPEN_STATUSES + %w[customer lost]).freeze
  TEMPERATURES = %w[hot warm cold].freeze
  LOST_REASONS = %w[price no_answer competitor not_interested bad_fit other].freeze

  included do
    belongs_to :status_changed_by, class_name: 'User', optional: true
    belongs_to :status_task, class_name: 'CrmTask', optional: true

    validates :status, inclusion: { in: STATUSES, message: ->(*) { I18n.t('crm_leads.errors.status_invalid') } }
    validates :temperature, inclusion: { in: TEMPERATURES, message: ->(*) { I18n.t('crm_leads.errors.temperature_invalid') } }, allow_nil: true
    validates :lost_reason, inclusion: { in: LOST_REASONS, message: ->(*) { I18n.t('crm_leads.errors.lost_reason_required') } }, if: :lost?
    validates :lost_reason_text, presence: { message: ->(*) { I18n.t('crm_leads.errors.lost_reason_text_required') } },
                                 if: -> { lost? && lost_reason == 'other' }
    validates :lost_reason_text, length: { maximum: 255, message: ->(*) { I18n.t('crm_leads.errors.lost_reason_text_too_long') } }

    before_validation -> { self.status_changed_at ||= marked_at }, on: :create

    scope :open_leads, -> { where(status: OPEN_STATUSES) }
    scope :set_by_card, ->(task) { where(status_task_id: task.id) }
  end

  def open_lead?
    OPEN_STATUSES.include?(status)
  end

  def customer?
    status == 'customer'
  end

  def lost?
    status == 'lost'
  end

  # Choosing "lost" again only updates the reason.
  def change_status!(new_status, user: nil, task: nil, lost_reason: nil, lost_reason_text: nil)
    reason = { lost_reason: lost_reason.presence, lost_reason_text: lost_reason_text.to_s.squish.presence }
    with_lock do
      next if status == new_status && !(lost? && reason != { lost_reason: self.lost_reason, lost_reason_text: self.lost_reason_text })

      previous = status
      assign_attributes(status: new_status, status_changed_at: Time.current, status_changed_by: person(user), status_task: task,
                        previous_status: (previous if task), **reason_columns(new_status, reason))
      save!
      log_change!('status', previous, new_status, user: user, task: task, **logged_reason)
    end
    self
  end

  # The card no longer supports the status it had set.
  def undo_card_status!(user: nil)
    change_status!(previous_status || 'new', user: user, lost_reason: lost_reason, lost_reason_text: lost_reason_text)
  end

  # A reason means the system chose it (Crm::Leads::Temperature). Any change,
  # by a person or by the system, starts the count to cool down again.
  def change_temperature!(new_temperature, user: nil, reason: nil)
    new_temperature = new_temperature.presence
    with_lock do
      next if temperature == new_temperature

      previous = temperature
      update!(temperature: new_temperature, temperature_changed_at: Time.current, temperature_auto: reason.present?)
      log_change!('temperature', previous, new_temperature, user: (user unless reason), reason: reason)
    end
    self
  end

  # Since when the lead has had no news: the last message of the contact or the
  # last change of temperature, whichever came later.
  def temperature_clock
    [temperature_changed_at, last_contact_message_at].compact.max || updated_at
  end

  # Merging contacts: a customer stays a customer and a known temperature is kept.
  def absorb!(other)
    absorb_details(other)
    if active && other.active && other.customer? && !customer?
      assign_attributes(other.slice(:status, :status_changed_at, :status_changed_by_id, :status_task_id, :previous_status))
    end
    save!
  end

  private

  # Temperature, last message and the empty fields of the record (CrmLeadRecord).
  def absorb_details(other)
    assign_attributes(other.slice(:temperature, :temperature_changed_at, :temperature_auto)) if temperature.nil?
    self.last_contact_message_at = [last_contact_message_at, other.last_contact_message_at].compact.max
    CrmLeadRecord::RECORD_FIELDS.each { |field| self[field] = other[field] if self[field].nil? }
  end

  # A lead that was lost and became a customer keeps the reason, so undoing the
  # conversion gives back the lead as it was.
  def reason_columns(new_status, reason)
    return reason if new_status == 'lost'

    new_status == 'customer' ? {} : { lost_reason: nil, lost_reason_text: nil }
  end

  def logged_reason
    lost? ? { reason: lost_reason, reason_text: lost_reason_text } : {}
  end

  def log_change!(field, from, to, user:, **details)
    CrmLeadChange.create!(account_id: account_id, contact_id: contact_id, user: person(user), field: field,
                          from_value: from, to_value: to, changed_at: Time.current, **details)
  end

  def person(user)
    user if user.is_a?(User)
  end
end
