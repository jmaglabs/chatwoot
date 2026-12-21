# == Schema Information
#
# Table name: crm_followup_runs
#
#  id              :bigint           not null, primary key
#  cursor          :jsonb            not null
#  end_reason      :string(60)
#  ended_at        :datetime
#  paused_at       :datetime
#  repeat_counts   :jsonb            not null
#  start_reason    :string(40)
#  state           :jsonb            not null
#  status          :integer          default("running"), not null
#  wake_at         :datetime
#  created_at      :datetime         not null
#  updated_at      :datetime         not null
#  account_id      :bigint           not null
#  contact_id      :bigint
#  conversation_id :bigint           not null
#  flow_id         :bigint           not null
#  started_by_id   :bigint
#
# Indexes
#
#  index_crm_followup_runs_on_account_id_and_ended_at            (account_id,ended_at)
#  index_crm_followup_runs_on_account_id_and_status              (account_id,status)
#  index_crm_followup_runs_on_conversation_id_and_status         (conversation_id,status)
#  index_crm_followup_runs_on_flow_id_and_created_at             (flow_id,created_at)
#  index_crm_followup_runs_on_status_and_wake_at                 (status,wake_at)
#  index_crm_followup_runs_one_active_per_flow_and_conversation  (flow_id,conversation_id) UNIQUE WHERE (status = ANY (ARRAY[0, 1]))
#
# Foreign Keys
#
#  fk_rails_...  (account_id => accounts.id) ON DELETE => cascade
#  fk_rails_...  (contact_id => contacts.id) ON DELETE => nullify
#  fk_rails_...  (conversation_id => conversations.id) ON DELETE => cascade
#  fk_rails_...  (flow_id => crm_followup_flows.id) ON DELETE => cascade
#  fk_rails_...  (started_by_id => users.id) ON DELETE => nullify
#
# `paused_at` is set while a person keeps the run on hold: it is still active
# (cancelling, resolving and customer replies work as always), but nothing is
# sent and its time does not run until someone resumes it.
class CrmFollowupRun < ApplicationRecord
  ACTIVE_STATUSES = %w[running waiting].freeze

  belongs_to :account
  belongs_to :flow, class_name: 'CrmFollowupFlow', inverse_of: :runs, counter_cache: :runs_count
  belongs_to :conversation
  belongs_to :contact, optional: true
  belongs_to :started_by, class_name: 'User', optional: true
  has_many :events, -> { order(:created_at, :id) }, class_name: 'CrmFollowupRunEvent', foreign_key: :run_id,
                                                    dependent: :delete_all, inverse_of: :run

  enum :status, { running: 0, waiting: 1, completed: 2, cancelled: 3, failed: 4 }

  scope :active, -> { where(status: ACTIVE_STATUSES) }
  scope :finished, -> { where.not(status: ACTIVE_STATUSES) }
  scope :due, ->(now = Time.current) { waiting.where(paused_at: nil, wake_at: ..now) }

  def active?
    ACTIVE_STATUSES.include?(status)
  end

  def paused?
    active? && paused_at.present?
  end

  def cursor_step_id
    (cursor || {})['step_id']
  end

  def current_step
    step_id = cursor_step_id
    step_id && flow.tree.find(step_id)
  end

  def state_value(key)
    (state || {})[key.to_s]
  end
end
