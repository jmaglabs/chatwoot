# == Schema Information
#
# Table name: labels
#
#  id              :bigint           not null, primary key
#  applies_to      :integer          default("both"), not null
#  color           :string           default("#1f93ff"), not null
#  description     :text
#  show_on_sidebar :boolean
#  title           :string
#  created_at      :datetime         not null
#  updated_at      :datetime         not null
#  account_id      :bigint
#
# Indexes
#
#  index_labels_on_account_id            (account_id)
#  index_labels_on_title_and_account_id  (title,account_id) UNIQUE
#
class Label < ApplicationRecord
  logs_activity name: :title

  include RegexHelper
  include AccountCacheRevalidator

  belongs_to :account

  # Where the label can be picked: on contacts, on conversations or on both.
  # Existing labels are "both". The pickers of the dashboard, the MCP and the
  # AI agents use it; labels already on a record stay there whatever the use.
  enum :applies_to, { both: 0, contact: 1, conversation: 2 }, prefix: true, validate: true

  scope :for_contacts, -> { where(applies_to: [:both, :contact]) }
  scope :for_conversations, -> { where(applies_to: [:both, :conversation]) }

  validates :title,
            presence: { message: I18n.t('errors.validations.presence') },
            format: { with: UNICODE_CHARACTER_NUMBER_HYPHEN_UNDERSCORE },
            uniqueness: { scope: :account_id }

  after_update_commit :update_associated_models
  default_scope { order(:title) }

  before_validation do
    self.title = title.downcase if attribute_present?('title')
  end

  def conversations
    account.conversations.tagged_with(title)
  end

  def messages
    account.messages.where(conversation_id: conversations.pluck(:id))
  end

  def reporting_events
    account.reporting_events.where(conversation_id: conversations.pluck(:id))
  end

  private

  def update_associated_models
    return unless title_previously_changed?

    Labels::UpdateJob.perform_later(title, title_previously_was, account_id)
  end
end
