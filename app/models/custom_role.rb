# == Schema Information
#
# Table name: custom_roles
#
#  id          :bigint           not null, primary key
#  description :string
#  name        :string
#  permissions :text             default([]), is an Array
#  created_at  :datetime         not null
#  updated_at  :datetime         not null
#  account_id  :bigint           not null
#
# Indexes
#
#  index_custom_roles_on_account_id  (account_id)
#

# A role the account creates for its team ("Funções"): what each person sees and does.
# The person stays an agent (AccountUser#role) and the role narrows or widens that access
# through AccountUser#allowed?. An area without permissions here follows the Agent access.
# People, inboxes, integrations, the roles, the AI and account settings stay with administrators.
class CustomRole < ApplicationRecord
  # Exactly one: which conversations of the person's inboxes they can open.
  CONVERSATION_LEVELS = %w[conversation_manage conversation_unassigned_manage conversation_participating_manage].freeze
  # These only make sense for who sees the area.
  NEEDS = {
    'contact_view' => %w[contact_delete contact_import contact_export campaign_manage],
    'crm_view' => %w[crm_edit crm_delete crm_all_funnels],
    # Automations run on every conversation of the account: only for who already sees all of them.
    'conversation_manage' => %w[automation_manage]
  }.freeze
  # Areas the fixed Agent role does not manage: a role grants them one by one.
  MANAGE_PERMISSIONS = %w[
    campaign_manage template_manage knowledge_base_manage ai_agent_manage
    team_manage label_manage custom_attribute_manage automation_manage social_manage
  ].freeze
  PERMISSIONS = [
    *CONVERSATION_LEVELS, 'conversation_reply', 'conversation_assign', 'conversation_update', 'conversation_delete',
    'conversation_export', 'attendance_view', 'webmail_view', 'call_view', 'call_make', 'call_recording',
    'contact_view', 'contact_edit', 'contact_delete', 'contact_import', 'contact_export',
    'crm_view', 'crm_edit', 'crm_delete', 'crm_all_funnels', 'report_manage', *MANAGE_PERMISSIONS
  ].freeze
  # The access of the fixed Agent role.
  AGENT_PERMISSIONS = %w[
    conversation_manage conversation_reply conversation_assign conversation_update conversation_export
    attendance_view webmail_view call_view call_make call_recording
    contact_view contact_edit crm_view crm_edit crm_delete
  ].freeze
  MAX_PER_ACCOUNT = 50

  audited associated_with: :account, only: %i[name description permissions]

  belongs_to :account
  has_many :account_users, dependent: :nullify

  before_validation :normalize_attributes

  validates :name, presence: true, length: { maximum: 60 }
  validates :description, length: { maximum: 200 }
  validate :name_is_free, if: :name_changed?
  validate :permissions_are_known, :one_conversation_level
  validate :within_account_limit, on: :create

  after_update_commit :refresh_people, if: :saved_change_to_permissions?

  scope :order_by_name, -> { order(arel_table[:name].lower, :id) }

  # Moves the people of this role to another one (nil: the fixed Agent role) and deletes it.
  # Each move is saved on its own, so the audit log shows it.
  def replace_with!(role)
    transaction do
      lock!
      account_users.find_each { |account_user| account_user.update!(custom_role: role) }
      account_users.reset
      destroy!
    end
  end

  private

  def normalize_attributes
    self.name = name.to_s.squish
    self.description = description.to_s.squish.presence
    chosen = Array(permissions).map(&:to_s)
    NEEDS.each { |view, actions| chosen -= actions unless chosen.include?(view) }
    self.permissions = (PERMISSIONS & chosen) + (chosen - PERMISSIONS).uniq
  end

  def name_is_free
    same_name = CustomRole.where(account_id: account_id).where.not(id: id).where(CustomRole.arel_table[:name].lower.eq(name.downcase))
    errors.add(:name, :taken) if same_name.exists?
  end

  def permissions_are_known
    errors.add(:permissions, :inclusion) if (permissions - PERMISSIONS).any?
  end

  def one_conversation_level
    errors.add(:base, I18n.t('errors.custom_role.conversation_level')) unless (permissions & CONVERSATION_LEVELS).one?
  end

  def within_account_limit
    errors.add(:base, I18n.t('errors.custom_role.limit', count: MAX_PER_ACCOUNT)) if account && account.custom_roles.count >= MAX_PER_ACCOUNT
  end

  def refresh_people
    Conversations::UnreadCounts::FilteredCountInvalidator.new(account).users_visibility_changed!(user_ids: account_users.pluck(:user_id))
    account_users.find_each(&:access_changed!)
  end
end
