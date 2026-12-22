class Api::V1::Accounts::Webmail::ThreadsController < Api::V1::Accounts::Webmail::BaseController
  MAX_THREAD_MESSAGES = 500

  before_action :set_thread, only: [:show, :destroy]
  before_action -> { require_permission!('conversation_update') }, only: [:bulk], if: :changing_threads?

  def index
    scope = ::Webmail::ThreadQuery.new(
      access: webmail_access, folder: params[:folder], inbox: selected_inbox, label: params[:label], query: params[:q]
    ).perform
    @total = scope.count
    @page = current_page
    page_records = scope.includes(:inbox, contact: { avatar_attachment: :blob }).page(@page).per(PER_PAGE)
    @rows = ::Webmail::ThreadRowsLoader.new(conversations: page_records, user: current_user).perform
  rescue ::Webmail::ThreadQuery::InvalidFolder
    render_webmail_error(:invalid_folder)
  end

  def show
    @row = ::Webmail::ThreadRowsLoader.new(conversations: [@thread], user: current_user).perform.first
    @messages = @thread.messages
                       .where.not(message_type: :activity)
                       .includes(:conversation, :sender, reactions: :user, attachments: { file_attachment: :blob })
                       .reorder(Arel.sql("#{::Webmail::MailDate::MESSAGE_SQL} DESC, messages.id DESC"))
                       .limit(MAX_THREAD_MESSAGES)
                       .to_a.reverse
    @can_delete = webmail_access.administrator? && @row.mailbox_folder == 'trash'
  end

  def bulk
    return render_webmail_error(:missing_threads) if Array(params[:ids]).compact_blank.empty?

    updated = ::Webmail::BulkActionService.new(
      access: webmail_access, ids: params[:ids], action: requested_bulk_action, labels: params[:labels]
    ).perform
    render json: { updated: updated }
  rescue ::Webmail::BulkActionService::InvalidAction
    render_webmail_error(:invalid_action)
  rescue ::Webmail::BulkActionService::InvalidLabels
    render_webmail_error(:invalid_labels)
  end

  def destroy
    authorize @thread, :destroy?
    return render_webmail_error(:delete_only_from_trash) unless MailboxThreadState.exists?(conversation_id: @thread.id, folder: 'trash')

    ::Conversations::DeleteService.new(conversation: @thread, user: current_user, ip: request.ip).perform
    head :ok
  end

  private

  # Archive, spam, trash and labels change the thread for everyone.
  def changing_threads?
    %w[read unread star unstar].exclude?(requested_bulk_action.to_s)
  end

  def set_thread
    @thread = webmail_access.find_thread!(params[:id])
  end

  # Rails reserves params[:action] for the controller action name, so the body
  # field is read from the raw request parameters.
  def requested_bulk_action
    request.request_parameters['action'].presence || params[:bulk_action]
  end
end
