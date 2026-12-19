# Follow-up queue: every follow-up in progress of the account. Administrators
# see all of them; agents see (and act on) the ones of their inboxes.
class Api::V1::Accounts::Crm::FollowupRunsController < Api::V1::Accounts::Crm::BaseController
  requires_account_module :crm_followups
  include CrmFollowupRunActions

  def index
    @runs = queue.page
    @next_steps = Crm::Followups::NextStep.for_runs(@runs)
    @flows = queue.flows
  end

  private

  def queue
    @queue ||= Crm::Followups::Queue.new(account: Current.account, user: current_user,
                                         filters: params.permit(:page, :q, :flow_id, :situation))
  end

  def reachable_runs
    queue.visible_runs
  end
end
