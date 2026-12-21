# Macros waiting for the customer's silence in this conversation. Any person who
# can see the conversation can cancel them.
class Api::V1::Accounts::Conversations::MacroRunsController < Api::V1::Accounts::Conversations::BaseController
  def index
    render json: { payload: runs.waiting.includes(:user).order(:wake_at, :id).map { |run| run_data(run) } }
  end

  def cancel
    # A run that ended meanwhile is not an error: the person gets what they asked for.
    Macros::Runner.new(runs.find(params[:id])).cancel!(current_user)
    head :ok
  end

  private

  def runs
    MacroRun.where(account_id: Current.account.id, conversation_id: @conversation.id)
  end

  def run_data(run)
    { id: run.id, macro_id: run.macro_id, macro_name: run.macro_name, started_by: run.user&.name, wake_at: run.wake_at.to_i }
  end
end
