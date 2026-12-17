# A request the team must answer, opened in a conversation by the internal AI
# agent (or the support triage pilot), never by a person. Cases show up in the
# Central de alertas next to the AI handoffs: "Novos" until someone takes the
# case (acknowledge!), "Atendendo" while it is taken, "Histórico" once resolved.
class SupportCase < ApplicationRecord
  CABLE_EVENT = 'crm.support_case.updated'.freeze

  belongs_to :conversation
  belongs_to :opened_by, class_name: 'User', optional: true
  belongs_to :resolved_by, class_name: 'User', optional: true
  belongs_to :acknowledged_by, class_name: 'User', optional: true
  belongs_to :source_message, class_name: 'Message', optional: true

  scope :open, -> { where(resolved_at: nil) }
  scope :resolved, -> { where.not(resolved_at: nil) }
  scope :unacknowledged, -> { open.where(acknowledged_at: nil) }
  scope :acknowledged, -> { open.where.not(acknowledged_at: nil) }

  validates :title, presence: true, length: { maximum: 160 }
  validates :details, presence: true, length: { maximum: 4000 }
  validates :resolution, presence: true, length: { maximum: 4000 }, if: :resolved_at?
  after_create_commit :dispatch_created_event
  after_update_commit :enqueue_pilot_reply, if: :saved_change_to_resolved_at?
  after_commit :broadcast_alert, on: [:create, :update]

  # "Novos" (open), "Atendendo" (acknowledged) or "Histórico" (resolved).
  def status
    return 'resolved' if resolved_at?

    acknowledged_at? ? 'acknowledged' : 'open'
  end

  # Takes the case. Only a new case changes: the first person stays on record.
  def acknowledge!(user)
    with_lock do
      next false if resolved_at? || acknowledged_at?

      update!(acknowledged_by: user, acknowledged_at: Time.current)
    end
  end

  def resolve!(resolution:, user:)
    with_lock do
      if resolved_at?
        errors.add(:base, :invalid)
        raise ActiveRecord::RecordInvalid, self
      end

      update!(resolution: resolution, resolved_at: Time.current, resolved_by: user)
    end
  end

  private

  # Same audience as the AI handoffs (administrators and inbox members), so the
  # sidebar count and the alerts page follow new, taken and resolved cases.
  def broadcast_alert
    account = conversation&.account
    return if account.nil?

    tokens = (conversation.inbox.members.pluck(:pubsub_token) + account.administrators.pluck(:pubsub_token)).compact.uniq
    return if tokens.empty?

    payload = { account_id: account.id, created: previously_new_record?,
                support_case: { id: id, status: status, conversation_id: conversation.display_id, title: title } }
    ActionCableBroadcastJob.perform_later(tokens, CABLE_EVENT, payload)
  end

  def dispatch_created_event
    Rails.configuration.dispatcher.dispatch(
      Events::Types::SUPPORT_CASE_CREATED, Time.zone.now,
      support_case: self, conversation: conversation, account: conversation.account, performed_by: Current.executed_by
    )
  end

  def enqueue_pilot_reply
    return unless source_message_id? && resolved_at?

    SupportTriage::ReplyJob.perform_later(id)
  end
end
