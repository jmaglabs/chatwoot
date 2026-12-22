# Pause, resume and cancel a follow-up run. Shared by the follow-up queue and by
# the conversation panel; each controller says which runs the person can reach
# (`reachable_runs`), and anything else is a 404.
module CrmFollowupRunActions
  extend ActiveSupport::Concern

  # A run that goes on sends messages to the customer; stopping one does not.
  included do
    before_action -> { require_permission!('conversation_reply') }, only: [:resume]
  end

  def pause
    change_run(:run_not_pausable) { |runner| runner.pause!(user: current_user) }
  end

  def resume
    change_run(:run_not_paused) { |runner| runner.resume!(user: current_user) }
  end

  def cancel
    change_run(:run_not_active) { |runner| runner.cancel!('cancelled_by_agent') }
  end

  private

  # The runner checks the run again under its row lock, so a run that ended or
  # changed meanwhile is an error and never a silent success.
  def change_run(error_key)
    @run = reachable_runs.find(params[:id])
    return render_followup_error(@run.active? ? error_key : :run_not_active) unless yield Crm::Followups::Runner.new(@run)

    @run.reload
    render_changed_run
  end

  def render_changed_run
    render 'api/v1/accounts/conversations/crm_followup_runs/show'
  end

  def render_followup_error(key)
    render json: { message: I18n.t("crm_followups.errors.#{key}") }, status: :unprocessable_entity
  end
end
