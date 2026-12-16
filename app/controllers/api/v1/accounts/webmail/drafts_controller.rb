class Api::V1::Accounts::Webmail::DraftsController < Api::V1::Accounts::Webmail::BaseController
  before_action :set_draft, only: [:show, :update, :destroy]

  def index
    scope = user_drafts.includes(:inbox, :conversation).recent_first
    scope = scope.where(inbox_id: selected_inbox.id) if selected_inbox
    scope = scope.where(conversation_id: webmail_access.find_thread!(params[:conversation_id]).id) if params[:conversation_id].present?
    @total = scope.count
    @page = current_page
    @drafts = scope.page(@page).per(PER_PAGE)
  end

  def show; end

  def create
    @draft = user_drafts.new
    assign_draft_attributes
    @draft.save!
    render :show
  end

  def update
    assign_draft_attributes
    @draft.save!
    render :show
  end

  def destroy
    @draft.destroy!
    head :ok
  end

  private

  def set_draft
    @draft = user_drafts.find(params[:id])
  end

  def assign_draft_attributes
    @draft.assign_attributes(draft_params)
    @draft.inbox = params[:inbox_id].present? ? webmail_access.find_inbox!(params[:inbox_id]) : nil if params.key?(:inbox_id)
    assign_thread if params.key?(:conversation_id)
    assign_forwarded_message if params.key?(:forwarded_message_id)
  end

  def assign_thread
    @draft.conversation = params[:conversation_id].present? ? webmail_access.find_thread!(params[:conversation_id]) : nil
  end

  def assign_forwarded_message
    message_id = params[:forwarded_message_id]
    @draft.forwarded_message = message_id.present? && @draft.conversation ? @draft.conversation.messages.find(message_id) : nil
  end

  def draft_params
    params.permit(:mode, :subject, :content, :to_emails, :cc_emails, :bcc_emails, to_emails: [], cc_emails: [], bcc_emails: [])
  end
end
