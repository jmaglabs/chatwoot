# One turn of the AI: what it did with a customer message (kind message), with
# the answer of the team in a case (kind case_reply) or with the guidance a
# person left when giving the conversation back (kind guidance), for the runs screen.
# Written by Crm::AiAgents::RunRecorder.
#
# outcome:
#   running   still working (or the worker died, see STALE_AFTER)
#   replied   queued an answer for the customer
#   handoff   passed the conversation to a person
#   not_used  wrote an answer that was not needed any more (see the steps)
#   not_sent  nothing was sent; problem says why
# problem: why the AI could not do its job, or nil. What happened to the answer
# afterwards is read from the outbound queue (Crm::AiAgents::RunDeliveries).
#
# cost_cents (also in the steps): US dollar cents.
#
# steps: the trail, only codes, ids, counts and the names an administrator gave
# (agents, routers and their subjects, stages, follow-ups). Never prompt, customer or answer text.
# == Schema Information
#
# Table name: crm_ai_runs
#
#  id              :bigint           not null, primary key
#  cost_cents      :decimal(14, 6)   default(0.0), not null
#  cost_currency   :string(3)        default("USD"), not null
#  finished_at     :datetime
#  input_tokens    :integer          default(0), not null
#  kind            :string(20)       not null
#  outcome         :string(20)       default("running"), not null
#  output_tokens   :integer          default(0), not null
#  problem         :string(60)
#  steps           :jsonb            not null
#  created_at      :datetime         not null
#  updated_at      :datetime         not null
#  account_id      :bigint           not null
#  conversation_id :bigint           not null
#  crm_ai_agent_id :bigint
#  source_id       :bigint           not null
#
# Indexes
#
#  index_crm_ai_runs_on_account_id_and_created_at  (account_id,created_at)
#  index_crm_ai_runs_on_conversation_id            (conversation_id)
#  index_crm_ai_runs_on_crm_ai_agent_id            (crm_ai_agent_id)
#
# Foreign Keys
#
#  fk_rails_...  (account_id => accounts.id) ON DELETE => cascade
#  fk_rails_...  (conversation_id => conversations.id) ON DELETE => cascade
#  fk_rails_...  (crm_ai_agent_id => crm_ai_agents.id) ON DELETE => nullify
#
class CrmAiRun < ApplicationRecord
  MESSAGE = 'message'.freeze
  CASE_REPLY = 'case_reply'.freeze
  GUIDANCE = 'guidance'.freeze
  KINDS = [MESSAGE, CASE_REPLY, GUIDANCE].freeze
  OUTCOMES = %w[running replied handoff not_used not_sent].freeze
  # A provider call ends long before this.
  STALE_AFTER = 10.minutes
  INTERRUPTED = 'interrupted'.freeze
  # An answer that stayed in the queue for these reasons is how it should be:
  # a person took over, the customer is served already or the AI was turned off.
  EXPECTED_SKIPS = %w[human_took_over conversation_closed ai_turned_off].freeze

  # 'BRL' only on a row saved by an image from before the dollar (see Crm::Ai::DollarConversion).
  attribute :cost_currency, :string, default: Crm::Ai::Pricing::CURRENCY

  belongs_to :account
  belongs_to :conversation
  belongs_to :crm_ai_agent, optional: true

  validates :kind, inclusion: { in: KINDS }
  validates :outcome, inclusion: { in: OUTCOMES }
  validates :source_id, presence: true
  validates :problem, length: { maximum: 60 }

  scope :recent_first, -> { order(created_at: :desc, id: :desc) }
  scope :with_failure, lambda {
    stale = where(outcome: 'running', created_at: ...STALE_AFTER.ago)
    where.not(problem: nil).or(stale).or(where(UNDELIVERED_SQL, **undelivered_values))
  }

  # The outbound rows of a run are the ones of its source (the customer message
  # or the case step), of the type its outcome creates.
  UNDELIVERED_SQL = <<~SQL.squish.freeze
    EXISTS (
      SELECT 1 FROM crm_outbound_messages bubbles LEFT JOIN messages ON messages.id = bubbles.message_id
      WHERE bubbles.source_id = crm_ai_runs.source_id AND bubbles.conversation_id = crm_ai_runs.conversation_id
        AND bubbles.source_type = CASE
          WHEN crm_ai_runs.kind = 'case_reply' AND crm_ai_runs.outcome = 'replied' THEN 'ai_case'
          WHEN crm_ai_runs.outcome = 'replied' THEN 'ai_agent'
          WHEN crm_ai_runs.outcome = 'handoff' THEN 'ai_handoff' END
        AND (bubbles.status = :failed
          OR (bubbles.status = :skipped AND COALESCE(bubbles.error_code, '') NOT IN (:expected))
          OR messages.status = :refused)
    )
  SQL

  def self.undelivered_values
    statuses = CrmOutboundMessage.statuses
    { failed: statuses[:failed], skipped: statuses[:skipped], expected: EXPECTED_SKIPS, refused: Message.statuses[:failed] }
  end

  # The type of the outbound rows this run created, or nil when it created none.
  def outbound_source
    return unless %w[replied handoff].include?(outcome)
    return Crm::SupportCases::OUTBOUND_SOURCE if kind == CASE_REPLY

    outcome == 'replied' ? Crm::AiAgents::OUTBOUND_SOURCE : Crm::AiAgents::HANDOFF_SOURCE
  end

  def interrupted?
    outcome == 'running' && created_at < STALE_AFTER.ago
  end

  def current_problem
    interrupted? ? INTERRUPTED : problem
  end

  # Why the turn ended the way it did: the reason of the handoff or of an
  # answer that was not used.
  def ending_reason
    steps.reverse.find { |step| step['type'] == outcome }&.fetch('reason', nil) if %w[handoff not_used].include?(outcome)
  end

  # The agent in charge at the end of the turn; its name stays after it is deleted.
  def agent_name
    crm_ai_agent&.name || steps.reverse.filter_map { |step| step['agent'] }.first
  end
end
