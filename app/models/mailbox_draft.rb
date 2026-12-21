# Server-side draft of a new email, reply or forward written in the Webmail
# mailbox. Drafts belong to one user and keep text fields only.
# == Schema Information
#
# Table name: mailbox_drafts
#
#  id                   :bigint           not null, primary key
#  bcc_emails           :text             default([]), not null, is an Array
#  cc_emails            :text             default([]), not null, is an Array
#  content              :text
#  mode                 :string           default("new"), not null
#  subject              :string(998)
#  to_emails            :text             default([]), not null, is an Array
#  created_at           :datetime         not null
#  updated_at           :datetime         not null
#  account_id           :bigint           not null
#  conversation_id      :bigint
#  forwarded_message_id :integer
#  inbox_id             :bigint
#  user_id              :bigint           not null
#
# Indexes
#
#  index_mailbox_drafts_on_account_id_and_user_id_and_updated_at  (account_id,user_id,updated_at)
#  index_mailbox_drafts_on_conversation_id                        (conversation_id)
#  index_mailbox_drafts_on_inbox_id                               (inbox_id)
#
# Foreign Keys
#
#  fk_rails_...  (account_id => accounts.id) ON DELETE => cascade
#  fk_rails_...  (conversation_id => conversations.id) ON DELETE => cascade
#  fk_rails_...  (forwarded_message_id => messages.id) ON DELETE => nullify
#  fk_rails_...  (inbox_id => inboxes.id) ON DELETE => cascade
#  fk_rails_...  (user_id => users.id) ON DELETE => cascade
#
class MailboxDraft < ApplicationRecord
  MODES = %w[new reply reply_all forward].freeze
  THREAD_MODES = %w[reply reply_all forward].freeze
  RECIPIENT_FIELDS = %i[to_emails cc_emails bcc_emails].freeze
  MAX_RECIPIENTS = 50
  MAX_ADDRESS_LENGTH = 320
  MAX_CONTENT_LENGTH = 100_000

  belongs_to :account
  belongs_to :user
  belongs_to :inbox, optional: true
  belongs_to :conversation, optional: true
  belongs_to :forwarded_message, class_name: 'Message', optional: true

  before_validation :inherit_inbox_from_conversation

  validates :mode, inclusion: { in: MODES }
  validates :subject, length: { maximum: 998 }
  validates :content, length: { maximum: MAX_CONTENT_LENGTH }
  validates :conversation, presence: true, if: :thread_mode?
  validate :inbox_is_an_email_inbox_of_the_account
  validate :conversation_belongs_to_account
  validate :forwarded_message_belongs_to_conversation
  validate :recipient_limits

  scope :recent_first, -> { order(updated_at: :desc, id: :desc) }

  RECIPIENT_FIELDS.each do |field|
    define_method(:"#{field}=") { |value| super(self.class.parse_recipients(value)) }
  end

  # Accepts an array or a comma separated string and returns unique, trimmed addresses.
  def self.parse_recipients(value)
    Array(value).flat_map { |item| item.to_s.split(',') }.map(&:strip).compact_blank.uniq
  end

  def thread_mode?
    THREAD_MODES.include?(mode)
  end

  private

  def inherit_inbox_from_conversation
    self.inbox_id = conversation.inbox_id if conversation.present?
  end

  def inbox_is_an_email_inbox_of_the_account
    return if inbox.blank?
    return if inbox.account_id == account_id && inbox.email?

    errors.add(:inbox, :invalid)
  end

  def conversation_belongs_to_account
    return if conversation.blank? || conversation.account_id == account_id

    errors.add(:conversation, :invalid)
  end

  def forwarded_message_belongs_to_conversation
    return if forwarded_message.blank?
    return if mode == 'forward' && forwarded_message.conversation_id == conversation_id

    errors.add(:forwarded_message, :invalid)
  end

  def recipient_limits
    RECIPIENT_FIELDS.each do |field|
      addresses = self[field]
      errors.add(field, :too_long, count: MAX_RECIPIENTS) if addresses.size > MAX_RECIPIENTS
      errors.add(field, :invalid) if addresses.any? { |address| address.length > MAX_ADDRESS_LENGTH }
    end
  end
end
