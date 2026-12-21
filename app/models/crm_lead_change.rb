# == Schema Information
#
# Table name: crm_lead_changes
#
#  id          :bigint           not null, primary key
#  changed_at  :datetime         not null
#  field       :string(20)       not null
#  from_value  :string(20)
#  reason      :string(20)
#  reason_text :string(255)
#  to_value    :string(20)
#  account_id  :bigint           not null
#  contact_id  :bigint           not null
#  task_id     :bigint
#  user_id     :bigint
#
# Indexes
#
#  index_crm_lead_changes_on_account_id_and_changed_at  (account_id,changed_at)
#  index_crm_lead_changes_on_contact_id                 (contact_id)
#  index_crm_lead_changes_on_task_id                    (task_id)
#
# One change of situation or temperature of a lead: when, from what to what and
# who did it. `task` is the card that caused it, when nobody chose it by hand.
class CrmLeadChange < ApplicationRecord
  FIELDS = %w[status temperature].freeze

  belongs_to :account
  belongs_to :contact
  belongs_to :user, optional: true
  belongs_to :task, class_name: 'CrmTask', optional: true

  validates :field, inclusion: { in: FIELDS }
  validates :changed_at, presence: true

  after_create_commit :dispatch_lead_updated

  private

  def dispatch_lead_updated
    Rails.configuration.dispatcher.dispatch(Events::Types::CRM_LEAD_UPDATED, Time.zone.now, lead_change: self)
  end
end
