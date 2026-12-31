# The configuration of an AI agent as one value: how it answers, what it knows,
# what it may do and who receives the conversation. It is what a draft holds
# and what a version keeps. The inboxes and the on/off
# switch are not part of it: they act right away and never come back with an old version.
module Crm::AiAgents::Config
  COLUMNS = %w[name provider model routing_description instructions knowledge_scope knowledge_item_ids knowledge_file_ids capabilities
               handoff_team_id handoff_assignee_id handoff_message voice_reply voice_provider voice_id voice_speed hear_audio see_images read_pdfs see_videos
               schedule closed_on_holidays out_of_hours_message filters tool_choices web_search web_search_provider media_creation image_model
               video_model].freeze
  ROUTES = 'route_agent_ids'.freeze
  FIELDS = (COLUMNS + [ROUTES]).freeze
  # Drafts and versions from before the choice: the agent read the whole base,
  # plus a text of its own (OLD_TEXT) that is only shown now.
  WHOLE_BASE = { 'knowledge_scope' => 'all', 'knowledge_item_ids' => [], 'knowledge_file_ids' => [] }.freeze
  # What a draft or version from before a field means: the whole base, no audios, photos nor PDFs, always open,
  # no filter, no tool of other systems, the web search of the account, answers in text and no images nor videos.
  DEFAULTS = WHOLE_BASE.merge('hear_audio' => false, 'see_images' => false, 'read_pdfs' => false, 'see_videos' => false, 'schedule' => nil,
                              'closed_on_holidays' => false, 'filters' => {}, 'out_of_hours_message' => nil, 'tool_choices' => [],
                              'web_search' => 'account', 'web_search_provider' => nil, 'voice_reply' => 'off', 'voice_provider' => nil,
                              'voice_id' => nil, 'voice_speed' => nil,
                              'media_creation' => 'off', 'image_model' => nil, 'video_model' => nil).freeze
  OLD_TEXT = 'knowledge'.freeze

  def self.of(agent) = columns_of(agent).merge(ROUTES => agent.routes.pluck(:target_agent_id).sort)

  def self.columns_of(agent) = COLUMNS.index_with { |column| agent[column].is_a?(String) ? agent[column].strip.presence : agent[column] }

  def self.changed_fields(before, after)
    before, after = [before, after].map { |config| DEFAULTS.merge(config.to_h) }
    FIELDS.reject { |field| comparable(before[field]) == comparable(after[field]) }
  end

  def self.comparable(value)
    # A list of ids compares without order; a schedule (days as hashes) keeps its order.
    return value.map(&:to_s).sort if value.is_a?(Array) && value.none?(Hash)

    value.presence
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
      'capabilities' => Array(config['capabilities']) & CrmAiAgent::CAPABILITIES,
      'filters' => filter_references(agent, config['filters'])
    }.merge(knowledge_references(agent, config), 'tool_choices' => CrmAiAgent.existing_tool_choices(account_id, config['tool_choices']))
  end
  private_class_method :references

  def self.knowledge_references(agent, config)
    {
      'knowledge_item_ids' => CrmKnowledgeItem.offered_to(agent).where(id: config['knowledge_item_ids']).order(:id).ids,
      'knowledge_file_ids' => CrmKnowledgeFile.offered_to(agent).where(id: config['knowledge_file_ids']).order(:id).ids
    }
  end
  private_class_method :knowledge_references

  # The filters without the labels and funnels that no longer exist.
  def self.filter_references(agent, filters)
    filters = Crm::AiAgents::EntryFilter.normalize(filters)
    labels = Label.where(account_id: agent.account_id).pluck(:title).map(&:downcase)
    funnels = CrmFunnel.where(account_id: agent.account_id).ids
    known = { 'labels' => labels, 'funnel_ids' => funnels }
    kept = filters.filter_map do |key, items|
      allowed = known.find { |kind, _| key.end_with?(kind) }&.last
      items &= allowed if allowed
      [key, items] if items.any?
    end
    kept.to_h
  end
  private_class_method :filter_references
end
