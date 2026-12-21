# A request the team must answer, opened in a conversation by the internal AI
# agent (or the support triage pilot), never by a person. Cases show up in the
# Atendimento next to the AI handoffs: "Novos" until someone takes the
# case (acknowledge!), "Atendendo" while it is taken, "Histórico" once resolved.
#
# The team answers through Crm::SupportCases::Reply and the AI tells the
# customer. Meanwhile the case waits (waiting_on: 'delivery' of the message, or
# the 'customer' answer). When something needs the team again (attention:
# 'not_sent', 'customer_answered' or 'customer_added') the case goes back to "Novos".
#
# A new case rings the team (bell, e-mail and push, as each person chose) and a
# case the team leaves without news rings again (Crm::SupportCases::RemindStaleJob).
# == Schema Information
#
# Table name: support_cases
#
#  id                 :bigint           not null, primary key
#  acknowledged_at    :datetime
#  attention          :string(20)
#  details            :text             not null
#  last_reminded_at   :datetime
#  outcome            :string(20)
#  pending_question   :string(160)
#  reminders_sent     :integer          default(0), not null
#  resolution         :text
#  resolved_at        :datetime
#  title              :string(160)      not null
#  waiting_on         :string(20)
#  created_at         :datetime         not null
#  updated_at         :datetime         not null
#  acknowledged_by_id :bigint
#  conversation_id    :bigint           not null
#  crm_ai_agent_id    :bigint
#  opened_by_id       :bigint
#  resolved_by_id     :bigint
#  source_message_id  :integer
#
# Indexes
#
#  idx_on_conversation_id_resolved_at_created_at_afef7e6004  (conversation_id,resolved_at,created_at)
#  index_support_cases_on_acknowledged_by_id                 (acknowledged_by_id)
#  index_support_cases_on_crm_ai_agent_id                    (crm_ai_agent_id)
#  index_support_cases_on_opened_by_id                       (opened_by_id)
#  index_support_cases_on_resolved_by_id                     (resolved_by_id)
#  index_support_cases_on_source_message_id                  (source_message_id)
#
# Foreign Keys
#
#  fk_rails_...  (acknowledged_by_id => users.id) ON DELETE => nullify
#  fk_rails_...  (conversation_id => conversations.id) ON DELETE => cascade
#  fk_rails_...  (crm_ai_agent_id => crm_ai_agents.id) ON DELETE => nullify
#  fk_rails_...  (opened_by_id => users.id) ON DELETE => nullify
#  fk_rails_...  (resolved_by_id => users.id) ON DELETE => nullify
#  fk_rails_...  (source_message_id => messages.id) ON DELETE => nullify
#
class SupportCase < ApplicationRecord
  CABLE_EVENT = 'crm.support_case.updated'.freeze
  WAITING_DELIVERY = 'delivery'.freeze
  WAITING_CUSTOMER = 'customer'.freeze
  NOT_SENT = 'not_sent'.freeze
  CUSTOMER_ANSWERED = 'customer_answered'.freeze
  # The customer asked or told something new while the case was open (SupportCaseEvent::CUSTOMER_ADDED).
  CUSTOMER_ADDED = 'customer_added'.freeze
  # Columns the reminders write; any other change means the case moved.
  REMINDER_COLUMNS = %w[reminders_sent last_reminded_at updated_at].freeze

  belongs_to :conversation
  belongs_to :opened_by, class_name: 'User', optional: true
  belongs_to :resolved_by, class_name: 'User', optional: true
  belongs_to :acknowledged_by, class_name: 'User', optional: true
  belongs_to :source_message, class_name: 'Message', optional: true
  belongs_to :crm_ai_agent, optional: true
  has_many :events, -> { order(:id) }, class_name: 'SupportCaseEvent', dependent: :delete_all, inverse_of: :support_case

  scope :open, -> { where(resolved_at: nil) }
  scope :resolved, -> { where.not(resolved_at: nil) }
  scope :unacknowledged, -> { open.where('support_cases.acknowledged_at IS NULL OR support_cases.attention IS NOT NULL') }
  scope :acknowledged, -> { open.where(attention: nil).where.not(acknowledged_at: nil) }

  validates :title, presence: true, length: { maximum: 160 }
  validates :details, presence: true, length: { maximum: 4000 }
  validates :resolution, presence: true, length: { maximum: 4000 }, if: :resolved_at?
  before_update :restart_reminders
  after_create_commit :dispatch_created_event, :notify_team
  after_update_commit :enqueue_pilot_reply, if: :saved_change_to_resolved_at?
  after_commit :broadcast_alert, on: [:create, :update]

  # "Novos" (open), "Atendendo" (acknowledged) or "Histórico" (resolved).
  def status
    return 'resolved' if resolved_at?

    acknowledged_at? && attention.nil? ? 'acknowledged' : 'open'
  end

  # Opened by the support triage pilot, which sends the team text as it is.
  def pilot?
    source_message_id?
  end

  # For the notifications (secondary actor).
  def push_event_data
    { id: id, title: title, status: status, conversation_id: conversation&.display_id }
  end

  # Who hears about the case: the person who took it while it is theirs, else the
  # members of the inbox; administrators always. NotificationBuilder still checks
  # that each one can see the conversation.
  def team_to_notify
    account = conversation.account
    ids = status == 'acknowledged' && acknowledged_by_id ? [acknowledged_by_id] : conversation.inbox.members.pluck(:id)
    User.where(id: (ids + account.administrators.pluck(:id)).uniq).order(:id)
  end

  # Since when the case waits for the team without news.
  def stalled_since
    last_reminded_at || updated_at
  end

  # Takes a case from "Novos". Two people clicking: the first stays on record.
  def acknowledge!(user)
    with_lock do
      next false unless status == 'open'

      update!(acknowledged_by: user, acknowledged_at: Time.current, attention: nil)
    end
  end

  # Closes the case without telling the customer (the pilot does tell them).
  def resolve!(resolution:, user:)
    with_lock do
      if resolved_at?
        errors.add(:base, :invalid)
        raise ActiveRecord::RecordInvalid, self
      end

      update!(resolution: resolution, resolved_at: Time.current, resolved_by: user, waiting_on: nil, attention: nil)
    end
  end

  private

  # The team moved the case: the next reminders count from now.
  def restart_reminders
    return unless (changed - REMINDER_COLUMNS).any?

    self.reminders_sent = 0
    self.last_reminded_at = nil
  end

  def notify_team
    Crm::SupportCases::NotifyTeamJob.perform_later(id, Crm::SupportCases::NOTIFY_OPENED)
  end

  # Same audience as the AI handoffs (administrators and inbox members), so the
  # sidebar count and the alerts page follow new, taken and resolved cases.
  def broadcast_alert
    account = conversation&.account
    return if account.nil?

    tokens = (conversation.inbox.members.pluck(:pubsub_token) + account.administrators.pluck(:pubsub_token)).compact.uniq
    return if tokens.empty?

    payload = { account_id: account.id, created: previously_new_record?,
                support_case: { id: id, status: status, conversation_id: conversation.display_id, title: title,
                                attention: (attention if saved_change_to_attention?) } }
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
