# One rating of the daily audit (Crm::Ai::DailyAudit): a conversation or a call
# of report_date, who handled it ('human', with agent_id, or 'ai', with
# crm_ai_agent_id), the weighted score 0-10 and the points of each criterion
# (scores: { criterion_id => 0..10 }), a one-line summary, an improvement tip
# and a short excerpt. Texts come from the AI with e-mails, documents and
# phone numbers masked. Status:
#   rated          the AI rated it;
#   no_transcript  a call without a transcript: only its data (call_data:
#                  direction, status, duration, missed, callback), no score;
#   error          the AI call failed; nothing else is saved.
# reaudit_requested_at: an administrator asked for it to be rated again
# (Auditoria da IA > Conversas); the next audit of that day rates it again.
# == Schema Information
#
# Table name: crm_ai_audit_reviews
#
#  id                   :bigint           not null, primary key
#  call_data            :jsonb            not null
#  channel              :string(15)       not null
#  excerpt              :string(300)
#  handled_by           :string(10)       not null
#  improvement          :string(500)
#  reaudit_requested_at :datetime
#  report_date          :date             not null
#  score                :decimal(4, 1)
#  scores               :jsonb            not null
#  status               :string(20)       not null
#  subject_type         :string(40)       not null
#  summary              :string(500)
#  created_at           :datetime         not null
#  updated_at           :datetime         not null
#  account_id           :bigint           not null
#  agent_id             :bigint
#  conversation_id      :bigint
#  crm_ai_agent_id      :bigint
#  subject_id           :bigint           not null
#
# Indexes
#
#  index_crm_ai_audit_reviews_on_agent_day    (account_id,agent_id,report_date)
#  index_crm_ai_audit_reviews_on_subject_day  (account_id,report_date,subject_type,subject_id) UNIQUE
#
# Foreign Keys
#
#  fk_rails_...  (account_id => accounts.id) ON DELETE => cascade
#
class CrmAiAuditReview < ApplicationRecord
  STATUSES = %w[rated no_transcript error].freeze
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

  scope :rated, -> { where(status: 'rated') }
  scope :on_day, ->(date) { where(report_date: date) }
  scope :settled, -> { where(reaudit_requested_at: nil) }
end
