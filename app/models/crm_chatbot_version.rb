# One published flow of a chatbot. It never changes: conversations in progress
# finish in the version they started with.
class CrmChatbotVersion < ApplicationRecord
  belongs_to :chatbot, class_name: 'CrmChatbot', inverse_of: :versions
  belongs_to :user, optional: true

  validates :number, uniqueness: { scope: :chatbot_id }

  scope :newest_first, -> { order(number: :desc) }
end
