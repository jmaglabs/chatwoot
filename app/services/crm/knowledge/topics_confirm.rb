# A person confirmed the topics of a file: each one becomes an article and the
# file is erased, with its original and the text read from it. All or nothing:
# any problem keeps the file as it was.
class Crm::Knowledge::TopicsConfirm
  # The file is not as the person saw it, or the topics cannot be saved.
  class Refused < StandardError
    attr_reader :code, :options

    def initialize(code, **options)
      @code = code
      @options = options
      super(code.to_s)
    end
  end

  def initialize(file, user:, token:, topics:)
    @file = file
    @user = user
    @token = token.to_s
    @topics = Array(topics)
  end

  # The new articles. Raises Refused or ActiveRecord::RecordInvalid.
  def perform
    CrmKnowledgeFile.transaction do
      @file.lock!
      ensure_as_seen!
      ensure_room!
      convert
    end
  end

  private

  def ensure_as_seen!
    draft = @file.topics_draft
    raise Refused, :topics_changed unless draft && draft['status'] == Crm::Knowledge::Topics::READY && draft['token'] == @token
    raise Refused, :topics_empty if @topics.empty?
  end

  # The file leaves its place to the first topic.
  def ensure_room!
    used = [CrmKnowledgeItem, CrmKnowledgeFile].sum { |model| model.where(account_id: @file.account_id).count } - 1
    room = [CrmKnowledgeItem::MAX_PER_ACCOUNT - used, 0].max
    raise Refused.new(:topics_too_many, count: room) if @topics.size > room
  end

  # The agents that had chosen the file are kept from before it goes: erasing it takes it out of them.
  def convert
    chose = [CrmAiAgent, InstagramCommentAgent].index_with { |model| choosing(model) }
    @file.destroy!
    items = @topics.map { |topic| create_item(topic) }
    chose.each { |model, ids| give(model, ids, items) }
    items
  end

  def choosing(model)
    scope = model.where(account_id: @file.account_id)
    chosen = scope.where('knowledge_file_ids @> ARRAY[?]::bigint[]', @file.id)
    chosen = chosen.or(scope.where('draft -> \'knowledge_file_ids\' @> ?::jsonb', [@file.id].to_json)) if model == CrmAiAgent
    chosen.lock.to_a
  end

  # `agents` are as they were before the file was erased.
  def give(model, agents, items)
    model.replace_knowledge_file(agents, @file.id, items.map(&:id)) if agents.any?
  end

  def create_item(topic)
    CrmKnowledgeItem.create!(
      account: @file.account, title: topic[:title], content: topic[:content], subject: topic[:subject], active: @file.active,
      file_name: @file.name, source: 'manual', created_by: @user, updated_by: @user
    )
  end
end
