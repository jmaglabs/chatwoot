# The "Blacklist" page: who is in it, why, since when and by whom.
class Api::V1::Accounts::ContactBlacklistEntriesController < Api::V1::Accounts::BaseController
  RESULTS_PER_PAGE = 25

  before_action { authorize ContactBlacklistEntry }

  def index
    entries = search(ContactBlacklistEntry.where(account_id: Current.account.id))
    @entries = entries.includes(:created_by, contact: { avatar_attachment: :blob }).order(created_at: :desc, id: :desc)
                      .page(params[:page]).per(RESULTS_PER_PAGE)
    @can_remove = policy(ContactBlacklistEntry).destroy?
  end

  # By the entry, because the contact may have been deleted.
  def destroy
    entry = ContactBlacklistEntry.find_by!(account_id: Current.account.id, id: params[:id])
    contact_id = entry.contact_id
    entry.contact ? ContactBlacklist.remove!(entry.contact) : entry.destroy!
    AuditLogs::Recorder.contact_blacklist(contact_id, Current.account, Current.user, request.remote_ip, action: 'blacklist_remove')
    head :ok
  end

  private

  def search(entries)
    query = params[:q].to_s.strip
    return entries if query.blank?

    text = "%#{ActiveRecord::Base.sanitize_sql_like(query)}%"
    contacts = Contact.arel_table
    fields = [contacts[:name], contacts[:email], contacts[:phone_number], ContactBlacklistEntry.arel_table[:reason]]
    entries.left_joins(:contact).where(fields.map { |field| field.matches(text) }.reduce(:or))
  end
end
