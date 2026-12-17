# == Schema Information
#
# Table name: message_status_events
#
#  id             :bigint           not null, primary key
#  event          :string           not null
#  external_error :text
#  occurred_at    :datetime         not null
#  created_at     :datetime         not null
#  account_id     :bigint           not null
#  message_id     :bigint           not null
#
# Indexes
#
#  index_message_status_events_on_account_id_and_occurred_at  (account_id,occurred_at)
#  index_message_status_events_on_message_id_and_occurred_at  (message_id,occurred_at)
#
# Foreign Keys
#
#  fk_rails_...  (account_id => accounts.id) ON DELETE => cascade
#  fk_rails_...  (message_id => messages.id) ON DELETE => cascade
#

# One step in the life of a message, with the time it happened. Written by
# MessageStatusTracking; read by "Ver detalhes da mensagem" and reports.
class MessageStatusEvent < ApplicationRecord
  EVENTS = %w[sent_to_platform delivered read failed edited deleted].freeze

  belongs_to :account
  belongs_to :message

  validates :event, inclusion: { in: EVENTS }
  validates :occurred_at, presence: true
end
