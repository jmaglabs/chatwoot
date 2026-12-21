# One published flow of a chatbot. It never changes: conversations in progress
# finish in the version they started with.
# == Schema Information
#
# Table name: crm_chatbot_versions
#
#  id         :bigint           not null, primary key
#  flow       :jsonb            not null
#  number     :integer          not null
#  created_at :datetime         not null
#  chatbot_id :bigint           not null
#  user_id    :bigint
#
# Indexes
#
#  index_crm_chatbot_versions_on_chatbot_id_and_number  (chatbot_id,number) UNIQUE
#
# Foreign Keys
#
#  fk_rails_...  (chatbot_id => crm_chatbots.id) ON DELETE => cascade
#  fk_rails_...  (user_id => users.id) ON DELETE => nullify
#
class CrmChatbotVersion < ApplicationRecord
  belongs_to :chatbot, class_name: 'CrmChatbot', inverse_of: :versions
  belongs_to :user, optional: true

  validates :number, uniqueness: { scope: :chatbot_id }

  scope :newest_first, -> { order(number: :desc) }
end
