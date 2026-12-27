# What the AI of the Criador de agentes proposed, made safe: only the fields of
# Crm::AiTeam::Builder::Context::FIELDS, with the sizes of an AI agent, and only
# providers with a key, teams, articles and actions of this account. A field
# that still does not pass the checks of the agent is left out (dropped).
#
#   proposal = Crm::AiTeam::Builder::Proposal.for_new(account, context, raw)
#   proposal.config   # => what creating the agent saves
#   proposal.valid?   # => false when even without the bad fields it is not an agent
class Crm::AiTeam::Builder::Proposal
  TEXT_LIMITS = { 'name' => 80, 'instructions' => CrmAiAgent::MAX_INSTRUCTIONS, 'routing_description' => CrmAiAgent::MAX_ROUTING_DESCRIPTION,
                  'handoff_message' => CrmAiAgent::MAX_HANDOFF_MESSAGE,
                  'out_of_hours_message' => CrmAiAgentHours::MAX_OUT_OF_HOURS_MESSAGE }.freeze
  # A field the checks refuse is dropped, but never these: without them there is no agent.
  REQUIRED = %w[name provider model].freeze
  CLEANERS = { 'capabilities' => :clean_capabilities, 'provider' => :clean_provider, 'model' => :clean_model,
               'schedule' => :clean_schedule, 'handoff_team_id' => :clean_team }.freeze
  ACCOUNT_AI = Crm::Ai::AccountProvider::ACCOUNT
  ALL_KNOWLEDGE = { 'knowledge_scope' => 'all', 'knowledge_item_ids' => [], 'knowledge_file_ids' => [] }.freeze

  attr_reader :config, :dropped, :errors

  # A new agent: the fields the AI left out take the defaults of a new agent.
  def self.for_new(account, context, raw)
    new(account, context, raw.to_h, agent: nil).tap(&:check_new!)
  end

  # Changes to `agent`, over its draft (or what is published, without one).
  def self.for_change(account, context, agent, raw)
    new(account, context, raw.to_h, agent: agent).tap(&:check_change!)
  end

  def initialize(account, context, raw, agent:)
    @account = account
    @context = context
    @agent = agent
    @raw = raw.stringify_keys.slice(*Crm::AiTeam::Builder::Context::FIELDS)
    @dropped = []
    @errors = []
    @config = clean
  end

  def valid?
    @errors.empty?
  end

  def check_new!
    @config['name'] ||= I18n.t('crm_ai_team.builder.default_name')
    fill_provider
    candidate = nil
    2.times do
      candidate = CrmAiAgent.new(account: @account, enabled: false)
      candidate.assign_attributes(@config.slice(*Crm::AiAgents::Config::COLUMNS))
      break if candidate.valid? || !drop_invalid(candidate.errors)
    end
    @errors = candidate.errors.full_messages unless candidate.valid?
  end

  def check_change!
    base = @context.base_config.to_h
    @config = @config.reject { |field, value| comparable(value) == comparable(base[field]) }
    2.times do
      Crm::AiAgents::Config.preview!(@agent, base.merge(@config))
      return
    rescue ActiveRecord::RecordInvalid => e
      @errors = e.record.errors.full_messages
      break unless drop_invalid(e.record.errors)
    end
  end

  private

  def clean
    config = @raw.each_with_object({}) do |(field, value), kept|
      cleaned = clean_field(field, value)
      cleaned == :drop ? @dropped << field : kept[field] = cleaned
    end
    knowledge(config)
  end

  def clean_field(field, value)
    return clean_text(field, value) if TEXT_LIMITS.key?(field)

    CLEANERS.key?(field) ? send(CLEANERS[field], value) : value
  end

  # The tools of other systems, web search and voice are never set here.
  def clean_capabilities(value)
    (Array(value).map(&:to_s) & CrmAiAgent::CAPABILITIES) | ['handoff']
  end

  def clean_provider(value)
    provider = value.to_s.downcase
    return provider if provider == ACCOUNT_AI && @context.account_ai?

    @context.ready_providers.include?(provider) ? provider : :drop
  end

  def clean_model(value)
    model = value.to_s.strip
    Crm::Ai::AccountProvider.model_format?(model) ? model : :drop
  end

  def clean_text(field, value)
    text = value.to_s.gsub(/\r\n?/, "\n").strip
    text = text.squish if field == 'name'
    return :drop if text.blank? && field == 'name'

    text.first(TEXT_LIMITS[field]).presence
  end

  # nil = always; a week that cannot be read is left out.
  def clean_schedule(value)
    return if value.blank?

    days = Crm::AiAgents::Schedule.normalize(value)
    days && Crm::AiAgents::Schedule.valid?(days) ? days : :drop
  end

  def clean_team(value)
    return if value.blank?

    Team.where(account_id: @account.id, id: value.to_i).pick(:id) || :drop
  end

  # Chosen articles only when the AI named some that exist; else the whole base.
  def knowledge(config)
    ids = config.delete('knowledge_item_ids')
    scope = config.delete('knowledge_scope')
    return config if scope.nil? && ids.nil?

    ids = known_items(ids)
    return config.merge(ALL_KNOWLEDGE.deep_dup) unless scope.to_s == 'selected' && ids.any?

    config.merge('knowledge_scope' => 'selected', 'knowledge_item_ids' => ids,
                 'knowledge_file_ids' => Array(@context.base_config.to_h['knowledge_file_ids']))
  end

  def known_items(ids)
    CrmKnowledgeItem.where(account_id: @account.id, active: true, crm_ai_agent_id: [nil, @agent&.id], id: Array(ids).map(&:to_i))
                    .order(:id).ids
  end

  # A new agent uses the main AI of the account, else a provider with a key and a model of it.
  def fill_provider
    provider = @config['provider'] || preferred_provider
    @config['provider'] = provider
    return @config['model'] = nil if provider == ACCOUNT_AI

    model = @config['model']
    owner = model && Crm::Ai::Pricing.provider_of(model)
    @config['model'] = Crm::Ai::AccountProvider.default_model_for(provider) if model.nil? || (owner.present? && owner != provider)
  end

  def preferred_provider
    return ACCOUNT_AI if @context.account_ai?

    agentless = Crm::Ai::AccountProvider.without_agent(@account).provider
    @context.ready_providers.include?(agentless) ? agentless : @context.ready_providers.first
  end

  # Drops the fields the checks refused. false when there is nothing to drop.
  def drop_invalid(errors)
    fields = errors.attribute_names.map(&:to_s)
    fields = fields.map { |field| field == 'knowledge_file_ids' ? 'knowledge_item_ids' : field }
    droppable = (fields & @config.keys) - REQUIRED
    droppable += %w[knowledge_scope knowledge_item_ids knowledge_file_ids] if fields.include?('knowledge_item_ids')
    droppable &= @config.keys
    return false if droppable.empty?

    @dropped |= droppable
    @config = @config.except(*droppable)
    true
  end

  def comparable(value)
    return value.map(&:to_s).sort if value.is_a?(Array) && value.none?(Hash)

    value.presence
  end
end
