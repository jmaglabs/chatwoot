# == Schema Information
#
# Table name: crm_ai_team_threads
#
#  id              :bigint           not null, primary key
#  last_message_at :datetime
#  title           :string(120)
#  created_at      :datetime         not null
#  updated_at      :datetime         not null
#  account_id      :bigint           not null
#  user_id         :bigint           not null
#
# Indexes
#
#  index_crm_ai_team_threads_on_owner_and_last  (account_id,user_id,last_message_at)
#
# Foreign Keys
#
#  fk_rails_...  (account_id => accounts.id) ON DELETE => cascade
#  fk_rails_...  (user_id => users.id) ON DELETE => cascade
#

# One chat of a person with the Equipe de IA (Central de IA). Only its owner sees it.
class CrmAiTeamThread < ApplicationRecord
  TITLE_LENGTH = 120

  belongs_to :account
  belongs_to :user
  has_many :messages, -> { order(:id) }, class_name: 'CrmAiTeamMessage', foreign_key: :thread_id, inverse_of: :thread,
                                         dependent: :delete_all

  scope :of, ->(account, user) { where(account_id: account.id, user_id: user.id) }
  scope :recent_first, -> { order(Arel.sql('COALESCE(last_message_at, created_at) DESC'), id: :desc) }

  # The title is the start of the first question.
  def title_from!(text)
    return if title.present?

    update!(title: text.to_s.squish.truncate(TITLE_LENGTH))
  end
end
