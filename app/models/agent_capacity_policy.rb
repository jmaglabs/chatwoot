# == Schema Information
#
# Table name: agent_capacity_policies
#
#  id              :bigint           not null, primary key
#  description     :text
#  exclusion_rules :jsonb            not null
#  name            :string(255)      not null
#  created_at      :datetime         not null
#  updated_at      :datetime         not null
#  account_id      :bigint           not null
#
# Indexes
#
#  index_agent_capacity_policies_on_account_id  (account_id)
#
# Limita quantas conversas abertas cada agente pode ter por caixa de entrada.
# Os agentes entram na política pelo account_user (agent_capacity_policy_id) e
# os limites ficam em inbox_capacity_limits.
class AgentCapacityPolicy < ApplicationRecord
  logs_activity name: :name

  belongs_to :account
  has_many :inbox_capacity_limits, dependent: :destroy
  has_many :inboxes, through: :inbox_capacity_limits
  has_many :account_users, dependent: :nullify
  has_many :users, through: :account_users

  validates :name, presence: true, length: { maximum: 255 }
  validate :validate_exclusion_rules

  before_validation :normalize_exclusion_rules

  def excluded_labels
    Array(exclusion_rules['excluded_labels']).compact_blank.map(&:to_s)
  end

  def exclude_older_than_hours
    hours = exclusion_rules['exclude_older_than_hours']
    hours.present? ? hours.to_i : nil
  end

  private

  def normalize_exclusion_rules
    rules = (exclusion_rules || {}).to_h.stringify_keys.slice('excluded_labels', 'exclude_older_than_hours')
    rules['excluded_labels'] = Array(rules['excluded_labels']).compact_blank.map(&:to_s).uniq if rules.key?('excluded_labels')
    rules['exclude_older_than_hours'] = rules['exclude_older_than_hours'].presence
    self.exclusion_rules = rules.compact
  end

  def validate_exclusion_rules
    hours = exclusion_rules['exclude_older_than_hours']
    return if hours.nil?
    return if hours.to_s.match?(/\A\d+\z/) && hours.to_i.positive?

    errors.add(:exclusion_rules, :invalid)
  end
end
