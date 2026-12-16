# Recent automated messages of one inbox (the queue behind the safety brakes).
# Administrators only. 50 per page, newest first.
class Api::V1::Accounts::Inboxes::CrmOutboundMessagesController < Api::V1::Accounts::BaseController
  PER_PAGE = 50

  before_action :fetch_inbox

  def index
    @page = [params[:page].to_i, 1].max
    rows = outbound_scope.offset((@page - 1) * PER_PAGE).limit(PER_PAGE + 1).to_a
    @next_page = rows.size > PER_PAGE ? @page + 1 : nil
    @outbound_messages = rows.first(PER_PAGE)
  end

  private

  def fetch_inbox
    @inbox = Current.account.inboxes.find(params[:inbox_id])
    authorize @inbox, :crm_send_guard?
  end

  def outbound_scope
    rows = CrmOutboundMessage.where(account_id: Current.account.id, inbox_id: @inbox.id).includes(:conversation).recent_first
    CrmOutboundMessage.statuses.key?(params[:status]) ? rows.where(status: params[:status]) : rows
  end
end
