# A conversation the AI agent passed to a human. While a handoff is open or
# acknowledged the AI stays quiet in that conversation; released gives it back.
#
# Open handoffs are the alerts of Atendimento: someone must look at
# the conversation. A person attends it (button "Assumir" or a public reply),
# which acknowledges it; the AI stays quiet until it is released.
class CrmAiHandoff < ApplicationRecord
  CABLE_EVENT = 'crm.ai_handoff.updated'.freeze
  # reply_limit is only in the history: the AI has no limit of answers any more.
  REASONS = %w[requested_by_ai customer_asked ai_unavailable reply_limit manual followup case_escalated audio_unread
               photo_unread pdf_unread video_unread tool_failed chatbot possible_spam possible_bot].freeze
  # Who writes seems not to be a customer: nothing is sent to them, it would only feed the other side.
  SILENT_REASONS = %w[possible_spam possible_bot].freeze
  # A chatbot passes conversations on as part of its flow: the AI reports leave it out.
  AI_REASONS = (REASONS - %w[chatbot]).freeze
  STATUSES = %w[open acknowledged released].freeze
  PAUSED_STATUSES = %w[open acknowledged].freeze
  MAX_SUMMARY = 2_000

  belongs_to :account
  belongs_to :conversation
  belongs_to :crm_ai_agent, optional: true
  belongs_to :acknowledged_by, class_name: 'User', optional: true
  belongs_to :released_by, class_name: 'User', optional: true

  validates :reason, inclusion: { in: REASONS }
  validates :status, inclusion: { in: STATUSES }

  before_validation { self.summary = summary.to_s.strip.truncate(MAX_SUMMARY).presence }

  scope :paused, -> { where(status: PAUSED_STATUSES) }
  scope :alerts, -> { where(status: 'open') }
  scope :attended, -> { where(status: 'acknowledged') }
  scope :by_ai, -> { where(reason: AI_REASONS) }
  scope :recent_first, -> { order(created_at: :desc, id: :desc) }

  def self.paused_for?(conversation)
    paused.exists?(conversation_id: conversation.id)
  end

  # The AI suspected spam or a robot and nobody of the team looked yet: nothing automatic goes to the contact.
  # since: only what was suspected after this time.
  def self.suspected?(conversation, since: nil)
    scope = alerts.where(conversation_id: conversation.id, reason: SILENT_REASONS)
    scope = scope.where(created_at: since..) if since
    scope.exists?
  end

  # Nothing automatic goes to who the AI suspects, also after the conversation was only closed (resolving
  # releases the alert, see Crm::AiAgents::BackOnResolve). It ends when a person attends the alert, answers or
  # gives the conversation back to the AI, or when the contact writes again after it was closed.
  def self.unwanted?(conversation)
    last = where(conversation_id: conversation.id).recent_first.first
    return false unless last && SILENT_REASONS.include?(last.reason) && last.acknowledged_at.nil? && last.released_by_id.nil?

    last.released_at.nil? || !conversation.messages.incoming.exists?(['messages.created_at > ?', last.released_at])
  end

  # A person has the conversation now: the alerts are attended and the AI stays
  # quiet, with a pause of its own when nothing kept it quiet yet.
  def self.attend!(conversation, user)
    alerts.where(conversation_id: conversation.id).find_each { |handoff| handoff.acknowledge!(user) }
    Crm::AiAgents.cancel_queued(conversation)
    return if paused_for?(conversation)

    agent = CrmAiAgent.for_conversation(conversation)
    return if agent.nil?

    create!(account_id: conversation.account_id, conversation_id: conversation.id, crm_ai_agent: agent,
            reason: 'manual', status: 'acknowledged', acknowledged_by: user, acknowledged_at: Time.current)
  end

  # Who answers a conversation nobody has takes its attended pause: nobody is on
  # record there (answered from the phone, passed to a team) or who was left the account.
  def self.claim!(conversation, user)
    return if conversation.assignee_id.present?

    people = AccountUser.where(account_id: conversation.account_id)
    return unless people.exists?(user_id: user.id)

    pauses = attended.where(conversation_id: conversation.id)
    pauses.where(acknowledged_by_id: nil).or(pauses.where.not(acknowledged_by_id: people.select(:user_id)))
          .find_each { |pause| pause.update!(acknowledged_by: user, acknowledged_at: Time.current) }
  end

  after_commit :broadcast_alert, on: [:create, :update]

  def release!(user = nil)
    # A person had it since: the router may choose the agent again.
    CrmAiConversationAgent.where(conversation_id: conversation_id).update_all(passed_on_purpose: false) # rubocop:disable Rails/SkipsModelValidations
    update!(status: 'released', released_by: user, released_at: Time.current)
  end

  # Marks the alert as attended. Only open handoffs change: the first person
  # who attends stays on record.
  def acknowledge!(user = nil)
    return false unless status == 'open'

    update!(status: 'acknowledged', acknowledged_by: user, acknowledged_at: Time.current)
  end

  def push_event_data
    { id: id, status: status, reason: reason, conversation_id: conversation.display_id,
      contact_name: conversation.contact&.name, inbox_name: conversation.inbox&.name }
  end

  private

  # People who can see the conversation get the change live (sidebar count,
  # alerts page and a toast for a new alert): administrators and inbox members.
  def broadcast_alert
    return if conversation.nil?

    tokens = Conversations::Audience.tokens(conversation)
    return if tokens.empty?

    payload = { account_id: account_id, created: previously_new_record?, handoff: push_event_data,
                email: Conversations::ChannelRule.email_conversation?(conversation) }
    ActionCableBroadcastJob.perform_later(tokens, CABLE_EVENT, payload)
  end
end
