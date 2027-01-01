# How a CrmAiAgent works with the others and with the team.
#
# consult_agent_ids: colleagues it may ask a question while it answers; it writes
# the answer itself (Crm::AiAgents::Consultation). Empty, the default: never.
#
# action_autonomy: before it changes something in another system (a tool in
# "action" mode, after the customer confirmed), 'ask' waits for a person of the
# team (CrmAiActionApproval) and 'auto' goes on by itself. Nothing else it does
# depends on it.
module CrmAiAgentTeamwork
  extend ActiveSupport::Concern

  ACTION_AUTONOMY = %w[ask auto].freeze
  MAX_CONSULT_AGENTS = 10

  included do
    validate :consult_agents_in_account, if: :will_save_change_to_consult_agent_ids?
    validates :action_autonomy, inclusion: { in: ACTION_AUTONOMY, message: ->(*) { error_text(:action_autonomy_invalid) } }

    before_validation do
      self.consult_agent_ids = Array(consult_agent_ids).compact_blank.map(&:to_i).uniq.sort
      self.action_autonomy = action_autonomy.to_s.strip.presence || 'ask'
    end
    before_destroy :leave_consult_lists
  end

  # The colleagues it may ask now: only the ones turned on.
  def consultable_agents
    return [] if consult_agent_ids.blank?

    CrmAiAgent.where(account_id: account_id, id: consult_agent_ids, enabled: true).where.not(id: id).order(:id).to_a
  end

  private

  def consult_agents_in_account
    return errors.add(:consult_agent_ids, self.class.error_text(:consult_too_many)) if consult_agent_ids.size > MAX_CONSULT_AGENTS

    found = CrmAiAgent.where(account_id: account_id, id: consult_agent_ids).where.not(id: id).count
    errors.add(:consult_agent_ids, self.class.error_text(:consult_invalid)) if found != consult_agent_ids.size
  end

  def leave_consult_lists
    CrmAiAgent.where(account_id: account_id).where('consult_agent_ids @> ?', [id].to_json).find_each do |other|
      other.update_columns(consult_agent_ids: other.consult_agent_ids - [id]) # rubocop:disable Rails/SkipsModelValidations
    end
  end
end
