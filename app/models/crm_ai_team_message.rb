# == Schema Information
#
# Table name: crm_ai_team_messages
#
#  id              :bigint           not null, primary key
#  actions         :jsonb            not null
#  agent_kind      :string(20)
#  content         :text             default(""), not null
#  error_code      :string(60)
#  role            :string(12)       not null
#  status          :string(20)       default("ok"), not null
#  created_at      :datetime         not null
#  updated_at      :datetime         not null
#  account_id      :bigint           not null
#  conversation_id :bigint
#  thread_id       :bigint           not null
#
# Indexes
#
#  index_crm_ai_team_messages_on_thread_id_and_id  (thread_id,id)
#
# Foreign Keys
#
#  fk_rails_...  (account_id => accounts.id) ON DELETE => cascade
#  fk_rails_...  (thread_id => crm_ai_team_threads.id) ON DELETE => cascade
#

# A message of a Central de IA chat: the question of the person (role user) or
# the answer of an agent (role assistant), with the buttons it offers (actions:
# [{ type, label, ... }], see Crm::AiTeam::Actions). The text of the person is
# kept here, in the chat they own, so they can read it again; it never goes to
# the usage rows.
class CrmAiTeamMessage < ApplicationRecord
  ROLES = %w[user assistant].freeze
  STATUSES = %w[ok error blocked].freeze
  MAX_CONTENT = 4_000

  belongs_to :thread, class_name: 'CrmAiTeamThread', inverse_of: :messages
  belongs_to :account

  validates :role, inclusion: { in: ROLES }
  validates :status, inclusion: { in: STATUSES }
  validates :agent_kind, inclusion: { in: CrmAiTeamAgent::KINDS }, allow_nil: true
  validates :content, length: { maximum: 20_000 }
end
