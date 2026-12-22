# The full record of a lead, filled in by the team: what the contact is
# interested in, how much it may be worth, the next step with its date and
# when it should close. Empty is allowed everywhere.
#
#   mark.update_record!(interest: 'Plano anual', estimated_value_cents: 150_000,
#                       next_step: 'Enviar proposta', next_step_at: 2.days.from_now)
module CrmLeadRecord
  extend ActiveSupport::Concern

  RECORD_FIELDS = %i[interest estimated_value_cents next_step next_step_at expected_close_on].freeze
  MAX_VALUE_CENTS = 100_000_000_000 # R$ 1 bilhão

  included do
    before_validation :squish_record_texts

    validates :interest, length: { maximum: 255, message: ->(*) { I18n.t('crm_leads.errors.interest_too_long') } }
    validates :next_step, length: { maximum: 255, message: ->(*) { I18n.t('crm_leads.errors.next_step_too_long') } }
    validates :estimated_value_cents,
              numericality: { only_integer: true, greater_than_or_equal_to: 0, less_than_or_equal_to: MAX_VALUE_CENTS,
                              message: ->(*) { I18n.t('crm_leads.errors.estimated_value_invalid') } },
              allow_nil: true

    scope :next_step_overdue, ->(now = Time.current) { open_leads.where(next_step_at: ...now) }
  end

  def update_record!(attributes)
    assign_attributes(attributes.to_h.symbolize_keys.slice(*RECORD_FIELDS))
    save!
    self
  end

  # Only an open lead can be late: a customer or a lost lead has no next step to chase.
  def next_step_overdue?(now = Time.current)
    open_lead? && next_step_at.present? && next_step_at < now
  end

  private

  def squish_record_texts
    self.interest = interest.to_s.squish.presence if interest_changed?
    self.next_step = next_step.to_s.squish.presence if next_step_changed?
  end
end
