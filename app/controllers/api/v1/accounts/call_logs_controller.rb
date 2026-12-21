# "Ligações" page: every call of the account in one list, WhatsApp, phone and video (CallLogFinder).
# Filters: source, inbox_id, situation, direction, agent_id, recorded, since, until (seconds), q; sort and page.
class Api::V1::Accounts::CallLogsController < Api::V1::Accounts::BaseController
  before_action :ensure_agent
  before_action -> { require_permission!('call_view') }

  def index
    render json: {
      payload: CallLogPresenter.rows(calls.keys),
      meta: { current_page: calls.page, per_page: CallLogFinder::PER_PAGE, total_count: calls.totals[:total], totals: calls.totals },
      options: options
    }
  end

  private

  def calls
    @calls ||= CallLogFinder.new(account: Current.account, user: Current.user, params: filter_params)
  end

  def options
    inboxes, agents = calls.options.values_at(:inboxes, :agents)
    {
      inboxes: inboxes.map { |inbox| CallLogPresenter.inbox_payload(inbox) },
      agents: agents.map { |agent| CallLogPresenter.agent_payload(agent) }
    }
  end

  def filter_params
    params.permit(:source, :inbox_id, :situation, :direction, :agent_id, :recorded, :since, :until, :q, :sort, :page)
  end

  def ensure_agent
    raise Pundit::NotAuthorizedError unless Current.user.is_a?(User)
  end
end
