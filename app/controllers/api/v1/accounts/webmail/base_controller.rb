class Api::V1::Accounts::Webmail::BaseController < Api::V1::Accounts::BaseController
  PER_PAGE = 25

  before_action :require_staff!
  requires_account_module :webmail

  private

  def require_staff!
    return if current_user.is_a?(User) && Current.account_user&.allowed?('webmail_view')

    raise Pundit::NotAuthorizedError
  end

  def webmail_access
    @webmail_access ||= ::Webmail::Access.new(user: current_user, account: Current.account)
  end

  def selected_inbox
    return if params[:inbox_id].blank?

    @selected_inbox ||= webmail_access.find_inbox!(params[:inbox_id])
  end

  def current_page
    [params[:page].to_i, 1].max
  end

  def user_drafts
    MailboxDraft.where(account_id: Current.account.id, user_id: current_user.id)
  end

  def render_webmail_error(key, status: :unprocessable_content)
    render json: { error: I18n.t("webmail.errors.#{key}") }, status: status
  end
end
