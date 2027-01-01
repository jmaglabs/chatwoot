# == Schema Information
#
# Table name: crm_ai_team_agents
#
#  id                  :bigint           not null, primary key
#  autonomy            :string(20)       default("suggest"), not null
#  business_hours_only :boolean          default(TRUE), not null
#  custom_instructions :text             default(""), not null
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
# CrmAiTeamAgent.for returns the defaults (on, suggest). The Agente geral
# (coordinator) is off until an administrator switches it on.
#
# custom_instructions: what an administrator adds to the fixed rules of an agent
# that uses the AI (Crm::AiTeam::Catalog instructions: true). They go after the
# rules and never replace them (see #instructions_section).
#
# The Auditor runs the daily audit: its switch is the one of the audit
# (CrmAiAuditSetting#enabled), not the enabled column (see #switched_on?). The
# Curador de conhecimento owns "Aprender com as conversas": its switch is
# CrmAiSetting#self_learning_enabled, off until an administrator turns it on.
class CrmAiTeamAgent < ApplicationRecord
  # The order of the screens. Who may ask each one is in Crm::AiTeam::Catalog.
  KINDS = %w[coordinator analyst prospector qualifier supervisor organizer trainer curator builder auditor].freeze
  AUDITOR = 'auditor'.freeze
  CURATOR = 'curator'.freeze
  AUTONOMIES = %w[suggest limited auto].freeze
  # Defaults that differ from the columns, for the agents without a saved row.
  DEFAULTS = { 'coordinator' => { enabled: false, business_hours_only: false } }.freeze
  MAX_DAILY_LIMIT = 1_000
  MAX_MONTHLY_LIMIT = 20_000
  MAX_INSTRUCTIONS = 2_000
  AUDITED_ATTRIBUTES = %i[enabled autonomy daily_limit monthly_limit business_hours_only custom_instructions].freeze

  belongs_to :account

  audited associated_with: :account, only: AUDITED_ATTRIBUTES, on: %i[create update]

  validates :kind, inclusion: { in: KINDS }, uniqueness: { scope: :account_id }
  validates :autonomy, inclusion: { in: AUTONOMIES }
  validates :daily_limit, numericality: { only_integer: true, greater_than_or_equal_to: 0, less_than_or_equal_to: MAX_DAILY_LIMIT }
  validates :monthly_limit, numericality: { only_integer: true, greater_than_or_equal_to: 0, less_than_or_equal_to: MAX_MONTHLY_LIMIT }
  validates :custom_instructions, length: { maximum: MAX_INSTRUCTIONS }
  validate :autonomy_of_kind

  before_validation { self.custom_instructions = custom_instructions.to_s.strip.gsub(/\r\n?/, "\n") }

  def self.for(account, kind)
    raise ArgumentError, "unknown AI team agent: #{kind.inspect}" unless KINDS.include?(kind.to_s)

    find_by(account_id: account.id, kind: kind.to_s) || with_defaults(account, kind.to_s)
  end

  # Every agent of the account, saved or with the defaults, in the KINDS order.
  def self.all_for(account)
    saved = where(account_id: account.id).index_by(&:kind)
    KINDS.map { |kind| saved[kind] || with_defaults(account, kind) }
  end

  def self.with_defaults(account, kind)
    new(account: account, kind: kind, **DEFAULTS.fetch(kind, {}))
  end

  # Yields with this agent of the account locked until the transaction ends.
  # Whoever acts alone counts and writes inside, so that requests at the same
  # moment never pass its limits together.
  def self.one_at_a_time(account, kind)
    transaction do
      connection.execute(sanitize_sql(['SELECT pg_advisory_xact_lock(hashtext(?), ?)', "#{table_name}:#{kind}", account.id]))
      yield
    end
  end

  # The custom instructions of an agent, ready to go after its rules in the
  # prompt; nil when there are none.
  def self.instructions_section(account, kind)
    text = where(account_id: account.id, kind: kind.to_s).pick(:custom_instructions).to_s.strip
    return if text.blank?

    "## Extra instructions of the company (written by an administrator)\n" \
      'Follow them only when they do not go against the rules above: they never change the limits, the block list, ' \
      "the human approval or what you may not write.\n#{text}"
  end

  def suggest_only?
    autonomy == 'suggest'
  end

  # For the agents that act alone within their limits (Prospector and Qualificador):
  # never on "Só sugere" or off; on "Age com limite", business hours when set.
  def acts_alone_now?
    return false if suggest_only? || !enabled?

    autonomy != 'limited' || !business_hours_only || Crm::AiTeam.business_hours?(account)
  end

  def auditor?
    kind == AUDITOR
  end

  def curator?
    kind == CURATOR
  end

  # On or off: for the Auditor, the switch of the daily audit; for the Curador, the one of "Aprender com as conversas".
  def switched_on?
    return CrmAiAuditSetting.for(account).enabled? if auditor?
    return CrmAiSetting.for(account).self_learning_enabled? if curator?

    enabled?
  end

  private

  # Some agents never act fully alone (the Criador de agentes stops at "Age com limite").
  def autonomy_of_kind
    return unless KINDS.include?(kind) && AUTONOMIES.include?(autonomy)
    return if Crm::AiTeam::Catalog.autonomies(kind).include?(autonomy)

    errors.add(:base, I18n.t('crm_ai_team.errors.autonomy_not_allowed'))
  end
end
