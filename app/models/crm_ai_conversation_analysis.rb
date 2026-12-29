# What the AI read in one conversation (Atendimento > Pendências, see
# Crm::Ai::PendingAnalysis), minutes after it was resolved (Crm::Ai::PendingAfterClose)
# or when an administrator asked for it:
#   situation   needs_reply       the customer waits for an answer of the team;
#               team_promise      the team promised something still not done;
#               waiting_customer  the team answered and waits for the customer;
#               resolved          nothing is left to do;
#               no_action         nothing to answer (spam, a greeting, a test...);
#   reason      why, in one line;
#   next_step   what the team should do next;
#   analyzed_at when; last_message_id the newest message it read, so a newer
#               message shows that the conversation changed since.
# One row per conversation: analysing again replaces it. A failed new analysis
# keeps the old result and only sets error_code. queued_run_id: the run that
# still has to analyse it.
# settled_at: it no longer counts, nothing is deleted. With settled_by, a person
#   marked it as done; without, the conversation was resolved after this reading,
#   which was made while people were still answering, and waits for a new one.
# Texts come from the AI with e-mails, documents and
# phone numbers masked. Nothing is ever sent to the customer.
class CrmAiConversationAnalysis < ApplicationRecord
  SITUATIONS = %w[needs_reply team_promise waiting_customer resolved no_action].freeze
  # What Atendimento > Pendências lists and counts.
  PENDING = %w[needs_reply team_promise].freeze
  # Only when the attendance ended: with it going on, what is missing is the attendance itself.
  CLOSED_STATUSES = %w[resolved snoozed].freeze
  REASON_CHARS = 300
  NEXT_STEP_CHARS = 400

  belongs_to :account
  belongs_to :conversation
  belongs_to :analyzed_by, class_name: 'User', optional: true
  belongs_to :settled_by, class_name: 'User', optional: true

  validates :situation, inclusion: { in: SITUATIONS }, allow_nil: true
  # Own limits (the columns take them): without these ApplicationRecord caps
  # every string at 255 characters, and a longer next step from the AI ended
  # the whole run with an error.
  validates :reason, length: { maximum: REASON_CHARS }
  validates :next_step, length: { maximum: NEXT_STEP_CHARS }
  validates :conversation_id, uniqueness: true

  scope :analyzed, -> { where.not(situation: nil) }
  scope :pending, -> { where(situation: PENDING) }
  scope :standing, -> { analyzed.where(settled_at: nil) }

  # Atendimento > Pendências: the resolved and snoozed conversations of visible
  # (what the person can see) the AI found still waiting for the team and nobody marked
  # as done, or only one situation when given. None without the AI module.
  def self.pending_conversations(account, visible, situation = nil)
    return visible.none unless AccountModules.enabled?(account, :ai_agents)

    situations = PENDING.include?(situation) ? [situation] : PENDING
    closed = Conversations::ChannelRule.without_phone(visible.where(status: CLOSED_STATUSES), account)
    closed.where(id: standing.where(account_id: account.id, situation: situations).select(:conversation_id))
  end

  def self.closed?(conversation)
    CLOSED_STATUSES.include?(conversation.status)
  end

  # Resolved: a reading made before that no longer counts (see settled_at).
  def self.outdate!(conversation, at)
    standing.where(conversation_id: conversation.id).where(analyzed_at: ...at)
            .update_all(settled_at: at, updated_at: Time.current) # rubocop:disable Rails/SkipsModelValidations
  end

  # conversation id => newest public message id, for the "mudou depois" note.
  def self.newest_message_ids(conversation_ids)
    Message.where(conversation_id: conversation_ids, private: false, message_type: %i[incoming outgoing])
           .unscope(:order).group(:conversation_id).maximum(:id)
  end

  # What the screens show (Atendimento cards and the conversation).
  def summary(newest_message_id)
    { situation: situation, reason: reason, next_step: next_step, analyzed_at: analyzed_at&.iso8601, error_code: error_code,
      changed_since: changed_since?(newest_message_id), queued: queued_run_id.present?, settled: settled_by_id.present? }
  end

  # "Marcar como feito", or taking it back (user nil).
  def settle!(user)
    update!(settled_at: user && Time.current, settled_by: user)
  end

  def outdated?
    settled_at.present? && settled_by_id.nil?
  end

  def changed_since?(newest_message_id)
    analyzed_at.present? && newest_message_id.present? && last_message_id.present? && newest_message_id > last_message_id
  end
end
