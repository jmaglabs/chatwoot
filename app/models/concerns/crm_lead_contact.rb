# Lead side of a contact: the mark and the scopes of the leads page.
module CrmLeadContact
  extend ActiveSupport::Concern

  included do
    has_one :crm_lead_mark, dependent: :delete, inverse_of: :contact

    # Contacts marked as leads (CrmLeadMark), by a rule or by hand.
    scope :marked_as_lead, -> { where(id: CrmLeadMark.active.select(:contact_id)) }
    scope :order_on_lead_marked_at, lambda { |direction|
      left_joins(:crm_lead_mark).order(
        Arel::Nodes::SqlLiteral.new(sanitize_sql_for_order("\"crm_lead_marks\".\"marked_at\" #{direction} NULLS LAST"))
      )
    }
  end
end
