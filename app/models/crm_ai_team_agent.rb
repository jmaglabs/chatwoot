# == Schema Information
#
# Table name: crm_ai_team_agents
#
#  id                  :bigint           not null, primary key
#  autonomy            :string(20)       default("suggest"), not null
#  business_hours_only :boolean          default(TRUE), not null
#  daily_limit         :integer          default(20), not null
#  enabled             :boolean          default(TRUE), not null
#  kind                :string(20)       not null
#  monthly_limit       :integer          default(300), not null
#  created_at          :datetime         not null
#  updated_at          :datetime         not null
#  account_id          :bigint           not null
#
# Indexes
#
#  index_crm_ai_team_agents_on_account_id_and_kind  (account_id,kind) UNIQUE
#
# Foreign Keys
#
#  fk_rails_...  (account_id => accounts.id) ON DELETE => cascade
#

# One AI agent of the "Equipe de IA" of an account, with a job (KINDS) and how
# far it may act alone (AUTONOMIES):
#   suggest  only proposes; a person approves each action (the default);
#   limited  acts alone within the limits of the day and month, and, when
#            business_hours_only, only in business hours; above them it proposes;
#   auto     acts alone, still within the limits.
# A row is created the first time an administrator saves the agent; until then
# CrmAiTeamAgent.for returns the defaults (on, suggest).
class CrmAiTeamAgent < ApplicationRecord
  # The order of the screens. Who may ask each one is in Crm::AiTeam::Catalog.
  KINDS = %w[analyst prospector qualifier supervisor organizer trainer].freeze
  AUTONOMIES = %w[suggest limited auto].freeze
  MAX_DAILY_LIMIT = 1_000
  MAX_MONTHLY_LIMIT = 20_000
  AUDITED_ATTRIBUTES = %i[enabled autonomy daily_limit monthly_limit business_hours_only].freeze

  belongs_to :account

  audited associated_with: :account, only: AUDITED_ATTRIBUTES, on: %i[create update]

  validates :kind, inclusion: { in: KINDS }, uniqueness: { scope: :account_id }
  validates :autonomy, inclusion: { in: AUTONOMIES }
  validates :daily_limit, numericality: { only_integer: true, greater_than_or_equal_to: 0, less_than_or_equal_to: MAX_DAILY_LIMIT }
  validates :monthly_limit, numericality: { only_integer: true, greater_than_or_equal_to: 0, less_than_or_equal_to: MAX_MONTHLY_LIMIT }

  def self.for(account, kind)
    raise ArgumentError, "unknown AI team agent: #{kind.inspect}" unless KINDS.include?(kind.to_s)

    find_by(account_id: account.id, kind: kind.to_s) || new(account: account, kind: kind.to_s)
  end

  # Every agent of the account, saved or with the defaults, in the KINDS order.
  def self.all_for(account)
    saved = where(account_id: account.id).index_by(&:kind)
    KINDS.map { |kind| saved[kind] || new(account: account, kind: kind) }
  end

  def suggest_only?
    autonomy == 'suggest'
  end
end
