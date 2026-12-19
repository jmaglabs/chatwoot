# The configuration of an AI agent as one value: how it answers, what it knows,
# what it may do and who receives the conversation. It is what a draft holds
# and what a version keeps. The inboxes, with their reply limit, and the on/off
# switch are not part of it: they act right away and never come back with an old version.
module Crm::AiAgents::Config
  COLUMNS = %w[name provider model routing_description instructions knowledge_scope knowledge_item_ids knowledge_file_ids
               capabilities handoff_team_id handoff_assignee_id handoff_message
               hear_audio see_images].freeze
  ROUTES = 'route_agent_ids'.freeze
  FIELDS = (COLUMNS + [ROUTES]).freeze
  # Drafts and versions from before the choice: the agent read the whole base,
  # plus a text of its own (OLD_TEXT) that is only shown now.
  WHOLE_BASE = { 'knowledge_scope' => 'all', 'knowledge_item_ids' => [], 'knowledge_file_ids' => [] }.freeze
  # What a draft or version from before a field means: the whole base, and neither audios nor photos.
  DEFAULTS = WHOLE_BASE.merge('hear_audio' => false, 'see_images' => false).freeze
  OLD_TEXT = 'knowledge'.freeze

  def self.of(agent)
    columns_of(agent).merge(ROUTES => agent.routes.pluck(:target_agent_id).sort)
  end

  def self.columns_of(agent)
    COLUMNS.index_with { |column| agent[column].is_a?(String) ? agent[column].strip.presence : agent[column] }
  end

  def self.changed_fields(before, after)
    before, after = [before, after].map { |config| DEFAULTS.merge(config.to_h) }
    FIELDS.reject { |field| comparable(before[field]) == comparable(after[field]) }
  end

  def self.comparable(value)
    value.is_a?(Array) ? value.map(&:to_s).sort : value.presence
  end
  private_class_method :comparable

  # Writes the fields that are present in `config` to the agent. Raises
  # ActiveRecord::RecordInvalid with a readable message.
  def self.apply!(agent, config, context: nil)
    config = config.to_h.stringify_keys
    agent.assign_attributes(config.slice(*COLUMNS))
    agent.save!(context: context)
    replace_routes!(agent, config[ROUTES]) if config.key?(ROUTES)
  end

  # The agent as it would be with `config`, checked and never saved.
  # Returns [agent, config with every field].
  def self.preview!(agent, config)
    config = config.to_h.stringify_keys
    candidate = CrmAiAgent.find(agent.id)
    candidate.assign_attributes(config.slice(*COLUMNS))
    raise ActiveRecord::RecordInvalid, candidate unless candidate.valid?

    route_ids = config.key?(ROUTES) ? valid_route_ids!(candidate, config[ROUTES]) : agent.routes.pluck(:target_agent_id)
    [candidate, columns_of(candidate).merge(ROUTES => route_ids.sort)]
  end

  def self.replace_routes!(agent, ids)
    ids = valid_route_ids!(agent, ids)
    agent.routes.where.not(target_agent_id: ids).destroy_all
    (ids - agent.routes.pluck(:target_agent_id)).each { |id| agent.routes.create!(target_agent_id: id) }
  end

  def self.valid_route_ids!(agent, ids)
    ids = Array(ids).map(&:to_i).uniq
    return ids if CrmAiAgent.where(account_id: agent.account_id, id: ids).where.not(id: agent.id).count == ids.size

    agent.errors.add(:route_agent_ids, CrmAiAgent.error_text(:route_invalid))
    raise ActiveRecord::RecordInvalid, agent
  end

  # `config` without the teams, people, agents, articles and files that no longer exist.
  def self.without_gone(agent, config)
    config = DEFAULTS.merge(config.slice(*FIELDS))
    config.merge(references(agent, config))
  end

  # What can be put back of an old configuration. Returns [config, names of the
  # fields that stay out]: what no longer exists is left blank, and a provider
  # or model the account cannot use now gives way to the one the agent uses.
  # The old knowledge text never comes back: the agent reads the base.
  def self.still_valid(agent, config)
    old_text = [OLD_TEXT].select { |field| config[field].present? }
    config = config.slice(*FIELDS)
    cleaned = without_gone(agent, config)
    candidate = CrmAiAgent.find(agent.id)
    candidate.assign_attributes(cleaned.slice(*COLUMNS))
    candidate.valid?
    cleaned = cleaned.merge(columns_of(agent).slice('provider', 'model')) if %i[provider model].any? { |field| candidate.errors.include?(field) }
    [cleaned, config.keys.reject { |field| config[field] == cleaned[field] } + old_text]
  end

  # Articles and files the agent chose that are turned off, so it does not read them. Happens after
  # going back to a version from before an article got a new version.
  def self.off_knowledge(agent)
    return [] if agent.whole_base?

    off = ->(model) { model.where(account_id: agent.account_id, active: false).order(:id) }
    off.call(CrmKnowledgeItem).where(id: agent.knowledge_item_ids).map { |item| { kind: 'article', id: item.id, name: item.title } } +
      off.call(CrmKnowledgeFile).where(id: agent.knowledge_file_ids).map { |file| { kind: 'file', id: file.id, name: file.name } }
  end

  def self.references(agent, config)
    account_id = agent.account_id
    {
      'handoff_team_id' => Team.where(account_id: account_id, id: config['handoff_team_id']).pick(:id),
      'handoff_assignee_id' => AccountUser.where(account_id: account_id, user_id: config['handoff_assignee_id']).pick(:user_id),
      ROUTES => CrmAiAgent.where(account_id: account_id, id: config[ROUTES]).where.not(id: agent.id).order(:id).ids,
      'capabilities' => Array(config['capabilities']) & CrmAiAgent::CAPABILITIES
    }.merge(knowledge_references(agent, config))
  end
  private_class_method :references

  def self.knowledge_references(agent, config)
    {
      'knowledge_item_ids' => CrmKnowledgeItem.offered_to(agent).where(id: config['knowledge_item_ids']).order(:id).ids,
      'knowledge_file_ids' => CrmKnowledgeFile.offered_to(agent).where(id: config['knowledge_file_ids']).order(:id).ids
    }
  end
  private_class_method :knowledge_references
end
