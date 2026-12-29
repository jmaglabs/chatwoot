# == Schema Information
#
# Table name: crm_ai_team_schedules
#
#  id          :bigint           not null, primary key
#  agent_kind  :string(20)       not null
#  enabled     :boolean          default(TRUE), not null
#  hour        :integer          default(8), not null
#  last_run_on :date
#  prompt      :string(500)      not null
#  created_at  :datetime         not null
#  updated_at  :datetime         not null
#  account_id  :bigint           not null
#  thread_id   :bigint
#  user_id     :bigint           not null
#
# Indexes
#
#  index_crm_ai_team_schedules_on_account_id_and_user_id  (account_id,user_id)
#  index_crm_ai_team_schedules_on_enabled_and_hour        (enabled,hour)
#
# Foreign Keys
#
#  fk_rails_...  (account_id => accounts.id) ON DELETE => cascade
#  fk_rails_...  (thread_id => crm_ai_team_threads.id) ON DELETE => nullify
#  fk_rails_...  (user_id => users.id) ON DELETE => cascade
#

# A question a person asked an agent to answer again every day at an hour of
# the account time zone ("Agendar todo dia às 8h"). The answer goes to the same
# chat of the Central de IA. Crm::AiTeam::ScheduleJob runs them.
class CrmAiTeamSchedule < ApplicationRecord
  logs_activity ignore: %i[last_run_on thread_id]

  MAX_PER_USER = 10

  belongs_to :account
  belongs_to :user
  belongs_to :thread, class_name: 'CrmAiTeamThread', optional: true

  validates :agent_kind, inclusion: { in: CrmAiTeamAgent::KINDS }
  validates :prompt, presence: true, length: { maximum: 500 }
  validates :hour, numericality: { only_integer: true, in: 0..23 }
  validate :not_too_many, on: :create

  scope :of, ->(account, user) { where(account_id: account.id, user_id: user.id) }

  private

  def not_too_many
    return if self.class.of(account, user).count < MAX_PER_USER

    errors.add(:base, I18n.t('crm_ai_team.errors.too_many_schedules', count: MAX_PER_USER))
  end
end
