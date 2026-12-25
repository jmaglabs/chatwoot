# What the AI read in one conversation (Atendimento > Pendências, see
# Crm::Ai::PendingAnalysis), when an administrator asked for it:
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
# still has to analyse it. Texts come from the AI with e-mails, documents and
# phone numbers masked. Nothing is ever sent to the customer.
class CrmAiConversationAnalysis < ApplicationRecord
  SITUATIONS = %w[needs_reply team_promise waiting_customer resolved no_action].freeze
  # What Atendimento > Pendências lists and counts.
  PENDING = %w[needs_reply team_promise].freeze
  REASON_CHARS = 300
  NEXT_STEP_CHARS = 400

  belongs_to :account
  belongs_to :conversation
  belongs_to :analyzed_by, class_name: 'User', optional: true

  validates :situation, inclusion: { in: SITUATIONS }, allow_nil: true
  validates :conversation_id, uniqueness: true

  scope :analyzed, -> { where.not(situation: nil) }
  scope :pending, -> { where(situation: PENDING) }

  # conversation id => newest public message id, for the "mudou depois" note.
  def self.newest_message_ids(conversation_ids)
    Message.where(conversation_id: conversation_ids, private: false, message_type: %i[incoming outgoing])
           .unscope(:order).group(:conversation_id).maximum(:id)
  end

  # What the screens show (Atendimento cards and the conversation).
  def summary(newest_message_id)
    { situation: situation, reason: reason, next_step: next_step, analyzed_at: analyzed_at&.iso8601, error_code: error_code,
      changed_since: changed_since?(newest_message_id), queued: queued_run_id.present? }
  end

  def changed_since?(newest_message_id)
    analyzed_at.present? && newest_message_id.present? && last_message_id.present? && newest_message_id > last_message_id
  end
end
