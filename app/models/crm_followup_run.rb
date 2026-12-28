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
# One pass of a follow-up flow over one conversation. `cursor.step_id` is the
# step to run next (or the step the run is waiting at). Only one running or
# waiting run per flow and conversation (partial unique index).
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

  # The AI suspects spam or another robot there and nobody of the team looked yet. A person who
  # starts a follow-up by hand after that knows what they do: only a later suspicion stops it.
  def unwanted_contact?
    return CrmAiHandoff.suspected?(conversation, since: created_at) if start_reason == 'manual'

    CrmAiHandoff.unwanted?(conversation)
  end

  def cursor_step_id
    (cursor || {})['step_id']
  end

  def current_step
    step_id = cursor_step_id
    step_id && flow.graph.find(step_id)
  end

  def state_value(key)
    (state || {})[key.to_s]
  end
end
