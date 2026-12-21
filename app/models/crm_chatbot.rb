# A chatbot: the flow an administrator draws. `draft` is what is being edited;
# customers only get the published version (CrmChatbotVersion). It answers in the
# inboxes it is linked to (CrmChatbotInbox).
# == Schema Information
#
# Table name: crm_chatbots
#
#  id                   :bigint           not null, primary key
#  description          :string(300)
#  draft                :jsonb
#  draft_saved_at       :datetime
#  enabled              :boolean          default(TRUE), not null
#  name                 :string(80)       not null
#  created_at           :datetime         not null
#  updated_at           :datetime         not null
#  account_id           :bigint           not null
#  draft_saved_by_id    :bigint
#  published_version_id :bigint
#
# Indexes
#
#  index_crm_chatbots_on_account_and_lower_name  (account_id, lower((name)::text)) UNIQUE
#
# Foreign Keys
#
#  fk_rails_...  (account_id => accounts.id) ON DELETE => cascade
#  fk_rails_...  (draft_saved_by_id => users.id) ON DELETE => nullify
#
class CrmChatbot < ApplicationRecord
  NAME_MAX = 80
  DESCRIPTION_MAX = 300

  audited associated_with: :account, only: %i[name enabled published_version_id]

  belongs_to :account
  belongs_to :draft_saved_by, class_name: 'User', optional: true
  belongs_to :published_version, class_name: 'CrmChatbotVersion', optional: true
  # Before the associations: the conversations in progress end first.
  before_destroy :stop_runs_before_destroy
  has_many :chatbot_inboxes, class_name: 'CrmChatbotInbox', foreign_key: :chatbot_id, dependent: :destroy, inverse_of: :chatbot
  has_many :inboxes, through: :chatbot_inboxes
  has_many :runs, class_name: 'CrmChatbotRun', foreign_key: :chatbot_id, dependent: :delete_all, inverse_of: :chatbot
  has_many :versions, class_name: 'CrmChatbotVersion', foreign_key: :chatbot_id, dependent: :delete_all, inverse_of: :chatbot
  # What the message blocks send (Crm::Chatbots::Media). A file shared with a copy
  # or a sent message stays until nothing uses it.
  has_many_attached :files

  before_validation { self.name = name.to_s.squish }
  before_validation { self.description = description.to_s.squish.presence }

  validates :name, presence: { message: ->(*) { I18n.t('crm_chatbots.errors.name_blank') } },
                   length: { maximum: NAME_MAX, message: ->(*) { I18n.t('crm_chatbots.errors.name_too_long', max: NAME_MAX) } }
  validates :name, uniqueness: { scope: :account_id, case_sensitive: false, message: ->(*) { I18n.t('crm_chatbots.errors.name_taken') } }
  validates :description, length: { maximum: DESCRIPTION_MAX,
                                    message: ->(*) { I18n.t('crm_chatbots.errors.description_too_long', max: DESCRIPTION_MAX) } }

  after_update_commit :turned_off, if: -> { saved_change_to_enabled? && !enabled? }

  # Ready to answer customers.
  scope :live, -> { where(enabled: true).where.not(published_version_id: nil) }

  # The live chatbots of an inbox, always in the same order.
  def self.live_in(inbox)
    live.joins(:chatbot_inboxes).where(account_id: inbox.account_id, crm_chatbot_inboxes: { inbox_id: inbox.id }).order(:id)
  end

  def live?
    enabled? && published_version_id.present?
  end

  # The flow on the editor: the draft or, without one, what is published.
  def current_flow
    draft || published_version&.flow || Crm::Chatbots::Flow::EMPTY
  end

  # Ends what is in progress. The conversations go on with whatever else answers
  # in the inbox or, when nothing does, to the team (release_bot_conversations_later).
  def stop_runs!(reason, inbox_id: nil)
    active = runs.active
    active = active.joins(:conversation).where(conversations: { inbox_id: inbox_id }) if inbox_id
    active.find_each { |run| Crm::Chatbots::Runner.new(run).cancel!(reason) }
  end

  private

  def turned_off
    stop_runs!('chatbot_turned_off')
    inboxes.find_each(&:release_bot_conversations_later)
  end

  def stop_runs_before_destroy
    stop_runs!('chatbot_deleted')
  end
end
