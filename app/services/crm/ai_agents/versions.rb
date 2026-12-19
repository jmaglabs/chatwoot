# Draft, publishing and history of one AI agent. The columns of the agent are
# always the published configuration, the one that answers customers; a draft
# waits in its own column until somebody publishes it. Every change of the
# published configuration, from any screen, becomes a version.
class Crm::AiAgents::Versions
  # Old texts are long: past this many versions the oldest ones go.
  KEPT = 50

  # An external AI (Mcp::AiAgents) asked to change something that is not as it read it any more.
  class Outdated < StandardError; end

  # user, or mcp_access when an external AI makes the change.
  def initialize(agent, user: nil, mcp_access: nil)
    @agent = agent
    @user = user
    @mcp_access = mcp_access
  end

  # Changes with any change of the published configuration or of the draft, by anybody.
  def self.revision(agent)
    content = [agent.id, Crm::AiAgents::Config.of(agent), agent.draft, agent.draft_saved_at&.to_f]
    Digest::SHA256.hexdigest(content.to_json).first(16)
  end

  # Saves a draft. A draft equal to what is published is no draft.
  def save_draft!(config)
    @agent.with_lock do
      keep_initial
      draft = Crm::AiAgents::Config.preview!(@agent, config).last
      if Crm::AiAgents::Config.changed_fields(Crm::AiAgents::Config.of(@agent), draft).empty?
        clear_draft
      else
        keep(draft: draft, draft_saved_at: Time.current, draft_saved_by_id: @user&.id,
             draft_mcp_access_id: @mcp_access&.id, draft_base_version: @agent.draft_base_version || @agent.published_version)
      end
    end
  end

  # Changes some fields of the draft, or of what is published when there is no draft, only while
  # nobody changed the agent since `revision` was read.
  def change_draft!(changes, revision:)
    @agent.with_lock do
      ensure_current!(revision)
      draft = @agent.draft.present? ? Crm::AiAgents::Config.without_gone(@agent, @agent.draft) : {}
      save_draft!(draft.merge(changes.stringify_keys))
    end
  end

  # Publishes the saved draft as it was read. A draft started from an older published version stays
  # for a person to compare: publishing it would undo what was published since.
  def publish_draft!(revision:)
    @agent.with_lock do
      ensure_current!(revision)
      raise Outdated, 'published' if @agent.draft.present? && @agent.draft_base_version != @agent.published_version

      publish! if @agent.draft.present?
    end
  end

  def discard_draft!
    @agent.with_lock { clear_draft }
  end

  # Publishes `config`, or the saved draft without one.
  def publish!(config = nil)
    change!('published') do
      config = config.presence || @agent.draft
      Crm::AiAgents::Config.apply!(@agent, config) if config.present?
      clear_draft
    end
  end

  # Puts an old version back in use. The draft, if any, stays. Returns the
  # fields that did not come back (see Crm::AiAgents::Config.still_valid).
  def restore!(version)
    missing = []
    change!('restored') do
      config, missing = Crm::AiAgents::Config.still_valid(@agent, version.config)
      Crm::AiAgents::Config.apply!(@agent, config, context: :restore)
    end
    missing
  end

  # A change made in what is published and in the draft at once (the new version of an article): a
  # draft that was up to date stays up to date, so publishing it does not look like undoing the change.
  def change_with_draft!(source)
    @agent.with_lock do
      keep_initial
      up_to_date = @agent.draft.present? && @agent.draft_base_version == @agent.published_version
      yield
      record(source)
      keep(draft_base_version: @agent.published_version) if up_to_date
    end
  end

  # Runs a change of the published configuration and records the version.
  def change!(source)
    @agent.with_lock do
      keep_initial
      yield
      record(source)
    end
  end

  def record(source)
    # A fresh copy: reloading @agent would drop its saved changes, and the model
    # needs them after the commit to know that it was turned off.
    config = Crm::AiAgents::Config.of(CrmAiAgent.find(@agent.id))
    last = @agent.versions.newest_first.first
    return if last && Crm::AiAgents::Config.changed_fields(last.config, config).empty?

    version = @agent.versions.create!(number: (last&.number || 0) + 1, source: source, config: config, user: @user, mcp_access: @mcp_access)
    keep(published_version: version.number)
    @agent.versions.where(number: ..(version.number - KEPT)).delete_all
  end

  # Text approved for the published instructions goes to the draft too, else
  # publishing the draft would lose it. A draft with no room stays as it is and
  # the screen says the published version changed.
  def add_to_draft!(text)
    draft = @agent.draft
    return if draft.blank?

    instructions = [draft['instructions'].to_s.strip.presence, text].compact.join("\n\n")
    return if instructions.length > CrmAiAgent::MAX_INSTRUCTIONS

    keep(draft: draft.merge('instructions' => instructions), draft_base_version: @agent.published_version)
  end

  private

  def ensure_current!(revision)
    raise Outdated, 'revision' unless self.class.revision(@agent) == revision.to_s
  end

  # Notes about the agent, not its configuration: an old value that is not
  # valid any more must not stop somebody from saving the draft that fixes it.
  def keep(attributes)
    @agent.update_columns(attributes) # rubocop:disable Rails/SkipsModelValidations
  end

  # Agents from before the history: keeps how they were before the first change.
  def keep_initial
    return if @agent.versions.exists?

    version = @agent.versions.create!(number: 1, source: 'initial', config: Crm::AiAgents::Config.of(@agent))
    keep(published_version: version.number)
  end

  def clear_draft
    keep(draft: nil, draft_saved_at: nil, draft_saved_by_id: nil, draft_mcp_access_id: nil, draft_base_version: nil)
  end
end
