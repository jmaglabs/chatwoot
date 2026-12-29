class Api::V1::Accounts::Webmail::RemoteMessagesController < Api::V1::Accounts::Webmail::RemoteBaseController
  before_action -> { require_permission!('conversation_reply') }, only: [:conversation]

  def index
    list = ::Webmail::Remote::MessageList.new(inbox, folder, page: current_page, query: params[:q]).perform
    render json: {
      payload: list.rows,
      meta: { total: list.total, page: list.page, per_page: ::Webmail::Remote::MessageList::PER_PAGE,
              approximate_order: list.approximate_order?, searched_terms: list.searched_terms }
    }
  end

  def show
    render json: { payload: remote_message.payload, meta: { can_open: !remote_message.sent_by_inbox? || opener.saved_message.present? } }
  end

  def attachment
    file = remote_message.file(params[:index].to_i)
    send_data file[:content], filename: file[:filename], type: 'application/octet-stream', disposition: 'attachment'
  end

  # Answering happens in a normal conversation.
  def conversation
    message = opener.perform
    render json: { conversation_id: message.conversation.display_id, message_id: message.id }
  end

  private

  def folder
    @folder ||= folder_list.find!(params[:remote_folder_id])
  end

  def remote_message
    @remote_message ||= ::Webmail::Remote::Message.new(inbox, folder, params[:id]).load
  end

  def opener
    @opener ||= ::Webmail::Remote::OpenConversation.new(inbox: inbox, user: current_user, remote_message: remote_message)
  end
end
