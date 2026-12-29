class Api::V1::Accounts::Webmail::AccountsController < Api::V1::Accounts::Webmail::BaseController
  def index
    @inboxes = webmail_access.inboxes.includes(:channel).order(:name, :id).to_a
    @unread_counts = ::Webmail::ThreadQuery.new(access: webmail_access, folder: 'inbox').perform
                                           .with_unread_messages.unscope(:order).group(:inbox_id).count
    @can_connect = webmail_access.administrator?
    @reads_whole_inbox = !::Conversations::RoleScope.new(Current.account_user).restricted?
  end
end
