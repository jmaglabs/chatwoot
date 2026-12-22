# Lead side of a contact: the mark and the scopes of the leads page.
module CrmLeadContact
  extend ActiveSupport::Concern

  included do
    has_one :crm_lead_mark, dependent: :delete, inverse_of: :contact
    has_many :crm_lead_changes, dependent: :delete_all

    # Contacts marked as leads (CrmLeadMark), by a rule or by hand.
    scope :marked_as_lead, -> { where(id: CrmLeadMark.active.select(:contact_id)) }
    scope :order_on_lead_marked_at, ->(direction) { order_on_lead_date(:marked_at, direction) }
    scope :order_on_lead_status_changed_at, ->(direction) { order_on_lead_date(:status_changed_at, direction) }
    scope :order_on_lead_next_step_at, ->(direction) { order_on_lead_date(:next_step_at, direction) }
  end

  class_methods do
    def order_on_lead_date(column, direction)
      date = CrmLeadMark.arel_table[column]
      left_joins(:crm_lead_mark).order((direction.to_s.casecmp?('desc') ? date.desc : date.asc).nulls_last)
    end
  end
end
