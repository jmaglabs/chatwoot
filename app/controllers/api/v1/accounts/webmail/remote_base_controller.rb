# Folders read straight from the email provider. They hold emails that never
# came to Chatwoot, so who only sees some conversations does not open them.
class Api::V1::Accounts::Webmail::RemoteBaseController < Api::V1::Accounts::Webmail::BaseController
  before_action :require_whole_inbox!

  rescue_from ::Webmail::Remote::Error, with: :render_remote_error

  private

  def require_whole_inbox!
    raise Pundit::NotAuthorizedError if ::Conversations::RoleScope.new(Current.account_user).restricted?
  end

  def inbox
    @inbox ||= webmail_access.find_inbox!(params[:inbox_id])
  end

  def folder_list
    @folder_list ||= ::Webmail::Remote::FolderList.new(inbox)
  end

  def render_remote_error(error)
    folder_list.forget if error.key == :remote_folder_missing
    render json: { error: error.message, code: error.key }, status: :unprocessable_content
  end
end
