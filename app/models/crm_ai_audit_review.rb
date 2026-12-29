# One rating of the daily audit (Crm::Ai::DailyAudit): a conversation or a call
# of report_date, who handled it ('human', with agent_id, or 'ai', with
# crm_ai_agent_id), the weighted score 0-10 and the points of each criterion
# (scores: { criterion_id => 0..10 }), a one-line summary, an improvement tip
# and a short excerpt. Texts come from the AI with e-mails, documents and
# phone numbers masked. Status:
#   rated          the AI rated it;
#   no_transcript  a call without a text to rate: only its data (call_data:
#                  direction, status, duration, missed, callback and, when it had a
#                  recording, the reason it gave no text), no score;
#   no_customer    a conversation where the customer wrote nothing since its last rating
#                  (only the company did): no AI call and no score;
#   not_applicable the AI read it and no criterion applies to it: no score;
#   error          the AI call failed, or its rating could not be saved; nothing else is saved,
#                  and the next reading of that day may rate it.
# since: the first day it read, when the service took more than one (CrmAiAuditWait).
# reaudit_requested_at: an administrator asked for it to be rated again
# (Auditoria da IA > Conversas); the next audit of that day rates it again.
class CrmAiAuditReview < ApplicationRecord
  STATUSES = %w[rated no_transcript no_customer not_applicable error].freeze
  NO_TRANSCRIPT = 'no_transcript'.freeze
  HANDLERS = %w[human ai].freeze
  CHANNELS = %w[conversation call].freeze
  SUBJECT_TYPES = %w[Conversation WhatsappVoiceCall TwilioVoiceCall].freeze
  LOW_SCORE = 6

  belongs_to :account
  belongs_to :subject, polymorphic: true, optional: true
  belongs_to :conversation, optional: true
  belongs_to :agent, class_name: 'User', optional: true
  belongs_to :crm_ai_agent, optional: true

  validates :status, inclusion: { in: STATUSES }
  validates :handled_by, inclusion: { in: HANDLERS }
  validates :channel, inclusion: { in: CHANNELS }
  validates :subject_type, inclusion: { in: SUBJECT_TYPES }
  validates :score, numericality: { greater_than_or_equal_to: 0, less_than_or_equal_to: 10 }, allow_nil: true
  # The limits of the columns: without them ApplicationRecord refuses more than 255 characters.
  validates :summary, :improvement, length: { maximum: 500 }
  validates :excerpt, length: { maximum: 300 }

  scope :rated, -> { where(status: 'rated') }
  scope :on_day, ->(date) { where(report_date: date) }
  # The ones of a later day that also read `date`.
  scope :covering, ->(date) { where(report_date: (date + 1).., since: ..date) }
  # Nothing to rate again: one with an error was not rated yet.
  scope :settled, -> { where(reaudit_requested_at: nil).where.not(status: 'error') }

  def settled?
    reaudit_requested_at.nil? && status != 'error'
  end
end
