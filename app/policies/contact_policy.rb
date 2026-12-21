class ContactPolicy < ApplicationPolicy
  def index?
    allowed?('contact_view')
  end

  def active?
    index?
  end

  def search?
    index?
  end

  def filter?
    index?
  end

  # Without the contact list, a person still sees who they are talking to.
  def show?
    user.is_a?(AgentBot) || index? || (record.is_a?(Contact) && talks_to_contact?)
  end

  def contactable_inboxes?
    show?
  end

  def create?
    index? && allowed?('contact_edit')
  end

  def update?
    allowed?('contact_edit') && show?
  end

  def destroy_custom_attributes?
    update?
  end

  def avatar?
    update?
  end

  def destroy?
    allowed?('contact_delete')
  end

  def import?
    allowed?('contact_import')
  end

  def export?
    allowed?('contact_export')
  end

  private

  def allowed?(permission)
    account_user.present? && account_user.allowed?(permission)
  end

  def talks_to_contact?
    return false if account_user.blank?

    conversations = account.conversations.where(contact_id: record.id)
    Conversations::PermissionFilterService.new(conversations, user, account).perform.exists?
  end
end
