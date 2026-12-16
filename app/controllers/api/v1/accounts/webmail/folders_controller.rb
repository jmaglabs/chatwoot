class Api::V1::Accounts::Webmail::FoldersController < Api::V1::Accounts::Webmail::BaseController
  def show
    drafts = user_drafts
    drafts = drafts.where(inbox_id: selected_inbox.id) if selected_inbox
    @counts = {
      inbox_unread: folder_scope('inbox').with_unread_messages.count,
      drafts: drafts.count,
      spam: folder_scope('spam').count
    }
    @labels = Current.account.labels.to_a
  end

  private

  def folder_scope(folder)
    ::Webmail::ThreadQuery.new(access: webmail_access, folder: folder, inbox: selected_inbox).perform.unscope(:order)
  end
end
