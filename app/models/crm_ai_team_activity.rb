# == Schema Information
#
# Table name: crm_ai_team_activities
#
#  id              :bigint           not null, primary key
#  action          :string(40)
#  agent_kind      :string(20)       not null
#  decided_at      :datetime
#  kind            :string(20)       not null
#  payload         :jsonb            not null
#  result          :jsonb            not null
#  status          :string(20)       not null
#  summary         :string(500)      default(""), not null
#  created_at      :datetime         not null
#  updated_at      :datetime         not null
#  account_id      :bigint           not null
#  conversation_id :bigint
#  decided_by_id   :bigint
#  thread_id       :bigint
#  user_id         :bigint
#
# Indexes
#
#  index_crm_ai_team_activities_on_account_id_and_created_at             (account_id,created_at)
#  index_crm_ai_team_activities_on_account_id_and_status_and_created_at  (account_id,status,created_at)
#  index_crm_ai_team_activities_on_agent_and_date                        (account_id,agent_kind,created_at)
#
# Foreign Keys
#
#  fk_rails_...  (account_id => accounts.id) ON DELETE => cascade
#  fk_rails_...  (decided_by_id => users.id) ON DELETE => nullify
#  fk_rails_...  (user_id => users.id) ON DELETE => nullify
#

# The log of the Equipe de IA ("Registro de atividades"): one row for each
# answer, proposal or action of an agent.
#   kind:   answer (it answered a question), proposal (it proposes an action
#           a person approves), action (it acted alone, within its autonomy),
#           note (@IA in a conversation), schedule (a daily report it delivered),
#           settings (an administrator changed its Instruções personalizadas:
#           payload instructions holds the saved version, "" = back to the default).
#   status: done, proposed (waiting for a person), approved (a person approved
#           and it ran), rejected, failed, blocked (the AI could not run).
# payload holds what the action needs (ids, counts, the search that found the
# leads), never customer messages; result holds what it did.
class CrmAiTeamActivity < ApplicationRecord
  # "assistant" is the AI asked with @IA in a conversation: not one of the agents.
  ASSISTANT = 'assistant'.freeze
  AGENT_KINDS = (CrmAiTeamAgent::KINDS + [ASSISTANT]).freeze
  KINDS = %w[answer proposal action note schedule settings].freeze
  STATUSES = %w[done proposed approved rejected failed blocked].freeze
  # What counts against the daily and monthly limits of an agent: actions that ran.
  COUNTED_STATUSES = %w[done approved].freeze
  SUMMARY_LENGTH = 500

  belongs_to :account
  belongs_to :user, optional: true
  belongs_to :decided_by, class_name: 'User', optional: true

  validates :agent_kind, inclusion: { in: AGENT_KINDS }
  validates :kind, inclusion: { in: KINDS }
  validates :status, inclusion: { in: STATUSES }
  validates :summary, length: { maximum: SUMMARY_LENGTH }

  before_validation { self.summary = summary.to_s.squish.truncate(SUMMARY_LENGTH) }

  scope :recent_first, -> { order(created_at: :desc, id: :desc) }
  scope :proposed, -> { where(status: 'proposed') }
  # Actions that ran (alone or approved): what the limits count.
  scope :counted_actions, -> { where(kind: %w[proposal action], status: COUNTED_STATUSES) }
  # What the person reaches: everything with the Chat, else only what is of the agents that work for every system.
  scope :within_reach_of, lambda { |account_user|
    account_user.system?(AccountSystems::CHAT) ? all : where(agent_kind: Crm::AiTeam::Catalog.shared_kinds)
  }

  def proposed?
    status == 'proposed'
  end

  def decide!(status, user, result = {})
    update!(status: status, decided_by: user, decided_at: Time.current, result: self.result.to_h.merge(result.to_h))
  end
end
