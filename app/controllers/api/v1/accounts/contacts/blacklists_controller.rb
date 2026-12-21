# Whether one contact is in the blacklist, why, and putting it in or taking it
# out. Taking out is for administrators only (ContactBlacklistEntryPolicy).
class Api::V1::Accounts::Contacts::BlacklistsController < Api::V1::Accounts::Contacts::BaseController
  before_action do
    authorize ContactBlacklistEntry
    @can_remove = policy(ContactBlacklistEntry).destroy?
  end

  def show
    @entry = ContactBlacklist.entry_for(@contact)
  end

  # Idempotent: 201 when added now, 200 when it was already there.
  def create
    @entry = ContactBlacklist.add!(@contact, reason: params[:reason].to_s.strip, created_by: Current.user)
    added = @entry.previously_new_record?
    AuditLogs::Recorder.contact_blacklist(@contact.id, Current.account, Current.user, request.remote_ip, action: 'blacklist_add') if added
    render :show, status: added ? :created : :ok
  end

  def destroy
    if ContactBlacklist.remove!(@contact)
      AuditLogs::Recorder.contact_blacklist(@contact.id, Current.account, Current.user, request.remote_ip, action: 'blacklist_remove')
    end
    render :show
  end

  private

  # Who talks to the customer must be able to honor the request.
  def required_permission
    :show?
  end
end
