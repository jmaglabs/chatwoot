# "Ligações" page: every call of the account in one list, WhatsApp, phone and video (CallLogFinder).
# Filters: source, inbox_id, situation, direction, agent_id, recorded, since, until (seconds), q; sort and page.
# twilio_call: one phone call for the panel of the page (call_id, or conversation_id with message_id). A phone call
# never opens as a conversation: the panel shows what the conversation keeps of it (log line, AI summary and transcript).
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

  def twilio_call
    call = calls.twilio_call(id: params[:call_id], conversation_id: params[:conversation_id], message_id: params[:message_id])
    raise ActiveRecord::RecordNotFound if call.nil?

    presenter = CallLogPresenter.new('twilio', call)
    render json: presenter.payload.merge(presenter.twilio_details(transcript: Current.account_user&.allowed?('call_recording')))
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
