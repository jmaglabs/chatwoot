# Starts a run of a flow on a conversation. Returns the run, or nil when the
# flow is off, the Follow-ups module is off for the account, the conversation
# belongs to another account or the flow is
# already running on that conversation (one active run per flow and
# conversation, enforced by a unique index).
class Crm::Followups::Starter
  REASONS = %w[manual silence stage_entered case_opened lead_received appointment_no_show ai_agent campaign chatbot].freeze

  def self.start(flow:, conversation:, reason:, started_by: nil)
    new(flow: flow, conversation: conversation, reason: reason, started_by: started_by).start
  end

  def initialize(flow:, conversation:, reason:, started_by: nil)
    @flow = flow
    @conversation = conversation
    @reason = reason.to_s
    @started_by = started_by.is_a?(User) ? started_by : nil
  end

  def start
    return nil unless startable?

    run = create_run
    return nil if run.nil?

    Crm::Followups::AdvanceJob.perform_later(run.id)
    run
  end

  private

  def startable?
    @flow.present? && @conversation.present? && @flow.active? && @flow.steps.present? &&
      @conversation.account_id == @flow.account_id && AccountModules.enabled?(@flow.account, 'crm_followups')
  end

  def create_run
    CrmFollowupRun.transaction(requires_new: true) do
      run = @flow.runs.create!(
        account_id: @flow.account_id, conversation: @conversation, contact_id: @conversation.contact_id,
        status: :running, cursor: { 'step_id' => @flow.tree.first_step_id },
        started_by: @started_by, start_reason: @reason
      )
      run.events.create!(account_id: run.account_id, kind: 'started',
                         detail: { reason: @reason, user: @started_by&.name }.compact)
      run
    end
  rescue ActiveRecord::RecordNotUnique
    nil
  end
end
