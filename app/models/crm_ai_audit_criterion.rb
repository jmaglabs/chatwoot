# What the daily audit (Crm::Ai::DailyAudit) rates in each conversation or
# call, written by an administrator: a name, an optional explanation, a weight
# (1 to 5) and a scale, 'score' (0 to 10) or 'yes_no'. The examples below are
# created the first time the page opens and can be edited or removed.
# == Schema Information
#
# Table name: crm_ai_audit_criteria
#
#  id          :bigint           not null, primary key
#  active      :boolean          default(TRUE), not null
#  description :string(300)
#  name        :string(80)       not null
#  position    :integer          default(0), not null
#  scale       :string(10)       default("score"), not null
#  weight      :integer          default(1), not null
#  created_at  :datetime         not null
#  updated_at  :datetime         not null
#  account_id  :bigint           not null
#
# Indexes
#
#  index_crm_ai_audit_criteria_on_account_position  (account_id,position)
#
# Foreign Keys
#
#  fk_rails_...  (account_id => accounts.id) ON DELETE => cascade
#
class CrmAiAuditCriterion < ApplicationRecord
  self.table_name = 'crm_ai_audit_criteria'

  SCALES = %w[score yes_no].freeze
  WEIGHTS = (1..5)
  MAX_PER_ACCOUNT = 15
  YES_NO_POINTS = { 'true' => 10.0, 'yes' => 10.0, 'false' => 0.0, 'no' => 0.0 }.freeze
  EXAMPLES = {
    'pt' => [
      ['Cordialidade', 'Cumprimentou, tratou o cliente com educação e manteve um tom amigável.', 2, 'score'],
      ['Tempo de resposta', 'Respondeu sem deixar o cliente esperando muito entre as mensagens.', 2, 'score'],
      ['Resolveu o problema', 'O cliente saiu com a dúvida ou o pedido resolvido.', 3, 'yes_no'],
      ['Seguiu o roteiro', 'Seguiu os passos e as regras de atendimento da empresa.', 1, 'score'],
      ['Ofereceu o próximo passo', 'Disse ao cliente o que acontece depois ou como continuar.', 1, 'yes_no']
    ],
    'en' => [
      ['Courtesy', 'Greeted the customer, was polite and kept a friendly tone.', 2, 'score'],
      ['Response time', 'Answered without leaving the customer waiting long between messages.', 2, 'score'],
      ['Solved the problem', 'The customer left with the question or request solved.', 3, 'yes_no'],
      ['Followed the script', "Followed the company's service steps and rules.", 1, 'score'],
      ['Offered the next step', 'Told the customer what happens next or how to continue.', 1, 'yes_no']
    ]
  }.freeze

  belongs_to :account

  validates :name, presence: true, length: { maximum: 80 }
  validates :description, length: { maximum: 300 }
  validates :weight, inclusion: { in: WEIGHTS }
  validates :scale, inclusion: { in: SCALES }
  validate :room_in_account, on: :create

  scope :ordered, -> { order(:position, :id) }
  scope :active, -> { where(active: true) }

  def self.seed_examples!(account)
    examples = EXAMPLES[account.locale.to_s.start_with?('pt') ? 'pt' : 'en']
    examples.each_with_index do |(name, description, weight, scale), index|
      create!(account: account, name: name, description: description, weight: weight, scale: scale, position: index)
    end
  end

  # 0-10 from what the AI answered: a number for 'score', true/false for
  # 'yes_no'; nil when it does not apply to this conversation.
  def points_for(value)
    return YES_NO_POINTS[value.to_s.downcase] if scale == 'yes_no'
    return unless value.is_a?(Numeric) || value.to_s.match?(/\A\d+(\.\d+)?\z/)

    value.to_f.clamp(0.0, 10.0)
  end

  def payload
    slice(:id, :name, :description, :weight, :scale, :position, :active)
  end

  private

  def room_in_account
    return if self.class.where(account_id: account_id).count < MAX_PER_ACCOUNT

    errors.add(:base, :too_many)
  end
end
