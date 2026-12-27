# == Schema Information
#
# Table name: crm_ai_settings
#
#  id                      :bigint           not null, primary key
#  agent_language          :string(10)
#  agent_tone              :string(20)
#  agentless_model         :string(120)
#  agentless_provider      :string(20)
#  alert_threshold_percent :integer          default(80), not null
#  api_base_url            :string(2048)
#  api_key                 :text
#  api_key_hint            :string(8)
#  api_key_updated_at      :datetime
#  default_agent_model     :string(120)
#  default_agent_provider  :string(20)
#  enabled                 :boolean          default(TRUE), not null
#  model                   :string(120)
#  monthly_budget_cents    :integer
#  openrouter_api_key      :text
#  openrouter_api_key_hint :string(8)
#  openrouter_api_key_updated_at :datetime
#  provider                :string(20)
#  self_learning_checked_until :datetime
#  self_learning_confirm_cents :integer      default(100), not null
#  self_learning_daily_limit :integer        default(10), not null
#  self_learning_enabled   :boolean          default(FALSE), not null
#  self_learning_schedule  :string(20)       default("daily"), not null
#  threshold_alerted_at    :datetime
#  web_search_allowed      :boolean          default(TRUE), not null
#  web_search_default      :boolean          default(FALSE), not null
#  web_search_fallback_provider :string(20)
#  web_search_max_per_conversation :integer  default(5), not null
#  web_search_provider     :string(20)
#  created_at              :datetime         not null
#  updated_at              :datetime         not null
#  account_id              :bigint           not null
#
# AI settings of one account (Configurações > Inteligência artificial): the optional
# monthly budget with its alert, and the provider and model of AI that runs without an
# agent ("Funções sem agente", agentless_*). AI agents never use that choice: each one has
# its own provider and model, or "IA principal da conta". The account's keys are in CrmAiProviderKey;
# without a key, AI makes no calls. ai_chain is the main AI and its reserves, in order:
# [{ provider:, key_id:, model: }] (Crm::Ai::AccountChain).
# Without a budget, calls are not limited (the cost is on
# the account's own key).
#
# Configurações da IA also holds what every agent starts with or follows:
# - default_agent_provider/model: what a new agent comes with (the screen fills it in);
# - agent_language and agent_tone: written in the prompt of every agent (Crm::AiAgents::Prompt),
#   the instructions of an agent win when they ask for another one; nil = the customer's
#   language and a polite tone;
# - web_search_*: the web search of the agents (Crm::Ai::WebSearch). web_search_allowed off
#   turns it off for every agent; web_search_default is what an agent on "Usar padrão da conta"
#   does; the provider and the fallback are used in this order.
#
# self_learning_*: "Aprender com as conversas", owned by the Curador de conhecimento
# of the Equipe de IA (its switch, its schedule, the conversations of the daily run and
# the estimate above which a request asks for a confirmation; see Crm::Ai::SelfLearning).
#
# provider, model, api_key* and api_base_url kept the only key of the account before
# CrmAiProviderKey, which still writes them so the previous image works after a rollback.
# Nothing reads them to make a call.
class CrmAiSetting < ApplicationRecord
  include CrmAiSettingLearning
  include CrmAiSettingChain

  # US dollar cents.
  MAX_BUDGET_CENTS = 100_000_000
  MIN_API_KEY_LENGTH = 12
  MAX_API_KEY_LENGTH = 500
  HINT_LENGTH = 4
  BUDGET_ATTRIBUTES = %w[monthly_budget_cents alert_threshold_percent].freeze
  # nil = the customer's language / a polite tone.
  AGENT_LANGUAGES = %w[pt-BR en es].freeze
  AGENT_TONES = %w[polite friendly formal casual].freeze
  WEB_SEARCH_ATTRIBUTES = %w[web_search_allowed web_search_default web_search_max_per_conversation web_search_provider
                             web_search_fallback_provider].freeze
  AGENT_DEFAULT_ATTRIBUTES = %w[default_agent_provider default_agent_model agent_language agent_tone].freeze
  # Columns with a default that a first save must keep to be left out of the audit log.
  DEFAULTED_ATTRIBUTES = %w[alert_threshold_percent web_search_allowed web_search_default web_search_max_per_conversation ai_chain].freeze
  KEY_ATTRIBUTES = %w[api_key openrouter_api_key].freeze
  # Blank on a first save that only touches other switches (not logged).
  UNSET_ON_DEFAULTS = %w[monthly_budget_cents api_key_hint openrouter_api_key_hint provider model api_base_url
                         agentless_provider agentless_model default_agent_provider default_agent_model agent_language agent_tone
                         web_search_provider web_search_fallback_provider].freeze
  # Audit logs: who changed the budget, the alert or the AI without an agent (and, before
  # CrmAiProviderKey, the key). A key itself is never audited, only its last characters.
  AUDITED_ATTRIBUTES = (BUDGET_ATTRIBUTES + %w[provider model api_key_hint api_key_updated_at api_base_url
                                               openrouter_api_key_hint openrouter_api_key_updated_at
                                               agentless_provider agentless_model ai_chain] +
                         AGENT_DEFAULT_ATTRIBUTES + WEB_SEARCH_ATTRIBUTES).freeze

  # Replaced by CrmAiBudgetAlert; the column stays for the previous image and goes in a later release.
  self.ignored_columns += %w[threshold_alerted_at]

  # 'BRL' only on a row saved by an image from before the dollar (see Crm::Ai::DollarConversion).
  attribute :budget_currency, :string, default: Crm::Ai::Pricing::CURRENCY

  belongs_to :account

  encrypts :api_key
  # No longer used nor shown since the Captain features left; keys saved before stay encrypted.
  encrypts :openrouter_api_key

  # A first save that keeps the defaults (self-learning switch, etc.) is not logged.
  audited associated_with: :account, only: AUDITED_ATTRIBUTES.map(&:to_sym), on: %i[create update],
          unless: :created_with_defaults?

  validates :account_id, uniqueness: true
  validates :monthly_budget_cents,
            numericality: { only_integer: true, greater_than: 0, less_than_or_equal_to: MAX_BUDGET_CENTS,
                            message: ->(*) { error_text(:budget_invalid) } },
            allow_nil: true
  validates :alert_threshold_percent,
            numericality: { only_integer: true, greater_than_or_equal_to: 1, less_than_or_equal_to: 100,
                            message: ->(*) { error_text(:threshold_invalid) } }
  validates :provider, inclusion: { in: Crm::Ai::AccountProvider::KEY_PROVIDERS, message: ->(*) { error_text(:provider_invalid) } },
                       allow_nil: true
  validates :model, format: { with: Crm::Ai::AccountProvider::MODEL_FORMAT, message: ->(*) { error_text(:model_invalid) } }, allow_nil: true
  validates :api_key, length: { in: MIN_API_KEY_LENGTH..MAX_API_KEY_LENGTH, message: ->(*) { error_text(:api_key_invalid) } },
                      format: { without: /\s/, message: ->(*) { error_text(:api_key_invalid) } }, allow_nil: true
  validates :openrouter_api_key, length: { in: MIN_API_KEY_LENGTH..MAX_API_KEY_LENGTH, message: ->(*) { error_text(:api_key_invalid) } },
                                 format: { without: /\s/, message: ->(*) { error_text(:api_key_invalid) } }, allow_nil: true
  validate :api_key_needs_encryption
  validate :api_base_url_allowed
  validate :agentless_choice_usable, if: :agentless_choice_changed?
  validate :default_agent_choice_usable, if: :default_agent_choice_changed?
  validates :agent_language, inclusion: { in: AGENT_LANGUAGES, message: ->(*) { error_text(:language_invalid) } },
                             allow_nil: true, if: :web_search_columns?
  validates :agent_tone, inclusion: { in: AGENT_TONES, message: ->(*) { error_text(:tone_invalid) } }, allow_nil: true,
                         if: :web_search_columns?
  validates :web_search_max_per_conversation,
            numericality: { only_integer: true, greater_than_or_equal_to: 1, less_than_or_equal_to: Crm::Ai::WebSearch::MAX_PER_CONVERSATION,
                            message: ->(*) { error_text(:web_search_max_invalid) } },
            if: :web_search_columns?
  validate :web_search_providers_usable, if: :web_search_columns?

  before_validation :normalize_choices
  before_validation :normalize_agentless_choice, if: :agentless_columns?
  before_validation :normalize_agent_defaults, if: :web_search_columns?
  before_validation :normalize_web_search_choice, if: :web_search_columns?
  before_validation :stamp_api_key
  after_update_commit :close_budget_alerts, if: :saved_change_to_monthly_budget_cents?

  # Saved settings of the account, or unsaved defaults (all off).
  def self.for(account)
    find_by(account_id: account.id) || new(account: account)
  end

  # The account key is only saved when Active Record Encryption is configured.
  # Kept here so specs can stub it without stubbing Chatwoot.encryption_configured?,
  # which other models read once, when they are first loaded.
  def self.encryption_available?
    Chatwoot.encryption_configured?
  end

  def self.error_text(key, **)
    I18n.t("crm_ai_settings.errors.#{key}", **)
  end

  def api_key_present?
    api_key.present?
  end

  def openrouter_api_key_present?
    openrouter_api_key.present?
  end

  # Whether agents on "Usar padrão da conta" search the web (the account switch also counts).
  def web_search_on_by_default?
    web_search_columns? && web_search_allowed && web_search_default
  end

  def assign_budget(budget_cents, threshold_percent)
    self.monthly_budget_cents = budget_cents
    self.budget_currency = Crm::Ai::Pricing::CURRENCY if monthly_budget_cents_changed?
    self.alert_threshold_percent = threshold_percent
    self
  end

  private

  # Whoever changed the limit knows how much was spent.
  def close_budget_alerts
    CrmAiBudgetAlert.where(account_id: account_id, acknowledged_at: nil).find_each { |alert| alert.acknowledge!(Current.user) }
  end

  # True only right after a create (changes already applied) that kept the defaults.
  def created_with_defaults?
    saved_change_to_id? && !has_changes_to_save? && existing(UNSET_ON_DEFAULTS).all? { |name| self[name].nil? } &&
      existing(DEFAULTED_ATTRIBUTES).all? { |name| self[name] == self.class.column_defaults[name] }
  end

  # Older data migrations save this model before some columns exist.
  def existing(names)
    names.select { |name| has_attribute?(name) }
  end

  def normalize_choices
    self.provider = provider.to_s.strip.downcase.presence
    self.model = model.to_s.strip.presence
    KEY_ATTRIBUTES.each { |name| self[name] = self[name].to_s.strip.presence if attribute_changed?(name) }
    self.api_base_url = api_base_url.to_s.strip.delete_suffix('/').presence
  end

  # Without a provider there is no model: AI without an agent is off. Nor with the main AI of the account.
  def normalize_agentless_choice
    self.agentless_provider = agentless_provider.to_s.strip.downcase.presence
    self.agentless_model = model_of_choice(agentless_provider, agentless_model)
  end

  # Older data migrations save this model before these columns exist.
  def agentless_columns?
    has_attribute?(:agentless_provider)
  end

  def agentless_choice_changed?
    agentless_columns? && (agentless_provider_changed? || agentless_model_changed?)
  end

  # Older data migrations save this model before these columns exist.
  def web_search_columns?
    has_attribute?(:web_search_allowed)
  end

  # Without a provider there is no model: a new agent starts empty.
  def normalize_agent_defaults
    self.default_agent_provider = default_agent_provider.to_s.strip.downcase.presence
    self.default_agent_model = model_of_choice(default_agent_provider, default_agent_model)
    self.agent_language = agent_language.to_s.strip.presence
    self.agent_language = nil if agent_language == 'auto'
    self.agent_tone = agent_tone.to_s.strip.downcase.presence
  end

  # The reserve is never the main one.
  def normalize_web_search_choice
    self.web_search_provider = web_search_provider.to_s.strip.downcase.presence
    self.web_search_fallback_provider = web_search_fallback_provider.to_s.strip.downcase.presence
    self.web_search_fallback_provider = nil if web_search_fallback_provider == web_search_provider
  end

  def default_agent_choice_changed?
    web_search_columns? && (default_agent_provider_changed? || default_agent_model_changed?)
  end

  def default_agent_choice_usable
    return if default_agent_provider.nil?

    Crm::Ai::ProviderChoice.new(account, default_agent_provider, default_agent_model, settings: self).errors.each do |attribute, code|
      code = :default_provider_without_model if code == :model_blank
      errors.add("default_agent_#{attribute}", self.class.error_text(code))
    end
  end

  # Only a choice that changed is checked, like the AI without an agent.
  def web_search_providers_usable
    %w[web_search_provider web_search_fallback_provider].each do |name|
      value = self[name]
      next if value.nil? || !attribute_changed?(name)

      if Crm::Ai::WebSearch::PROVIDER_IDS.exclude?(value)
        errors.add(name, self.class.error_text(:web_search_provider_invalid))
      elsif CrmAiWebSearchKey.usable.where(account_id: account_id, provider: value).none?
        errors.add(name, self.class.error_text(:web_search_provider_without_key))
      end
    end
  end

  # Only a choice that changed is checked: removing a key keeps the choice, which stays
  # blocked until there is a key again.
  def agentless_choice_usable
    return if agentless_provider.nil?

    Crm::Ai::ProviderChoice.new(account, agentless_provider, agentless_model, settings: self).errors.each do |attribute, code|
      errors.add("agentless_#{attribute}", self.class.error_text(code))
    end
  end

  # Only the last characters are kept in clear, for the screen and the audit log.
  def stamp_api_key
    if api_key_changed?
      self.api_key_hint = api_key&.last(HINT_LENGTH)
      self.api_key_updated_at = api_key.present? ? Time.current : nil
    end
    return unless openrouter_api_key_changed?

    self.openrouter_api_key_hint = openrouter_api_key&.last(HINT_LENGTH)
    self.openrouter_api_key_updated_at = openrouter_api_key.present? ? Time.current : nil
  end

  def api_key_needs_encryption
    return if self.class.encryption_available?

    KEY_ATTRIBUTES.each do |name|
      errors.add(name, self.class.error_text(:encryption_unavailable)) if attribute_changed?(name) && self[name].present?
    end
  end

  def api_base_url_allowed
    return if api_base_url.blank? || !api_base_url_changed?

    violation = Integrations::ExternalContactLookup::EndpointPolicy.violation(api_base_url)
    errors.add(:api_base_url, self.class.error_text("api_base_url_#{violation}")) if violation
  end
end
