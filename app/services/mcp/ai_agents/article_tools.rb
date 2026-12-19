# Tools of Mcp::AiAgents::Tools for the knowledge base. What an external AI writes stays turned off
# until an administrator turns it on, so a change never edits an article that people wrote or that
# the agents read: it becomes a new version of it, waiting in `replaces`.
module Mcp::AiAgents::ArticleTools
  # Articles of external AIs waiting for an administrator: they share the limit of the base.
  MAX_WAITING = 50

  private

  def articles
    CrmKnowledgeItem.where(account_id: @account.id)
  end

  def article
    @article ||= find_article(articles)
  end

  def find_article(scope)
    found = scope.find_by(id: @args['article_id'])
    raise Mcp::Tools::Error, 'Article not found in this account. See list_knowledge_articles.' if found.nil?

    @target = { article_id: found.id }
    found
  end

  def tool_list_knowledge_articles
    list = articles.includes(:mcp_access).recent_first
    list = list.where(active: @args['status'] == 'on') if %w[on off].include?(@args['status'])
    { articles: list.map { |item| Mcp::AiAgents::Presenter.article_summary(item) }, max_articles_and_files: CrmKnowledgeItem::MAX_PER_ACCOUNT }
  end

  def tool_list_knowledge_files
    { files: CrmKnowledgeFile.where(account_id: @account.id).recent_first.map { |file| Mcp::AiAgents::Presenter.file_summary(file) } }
  end

  def tool_get_knowledge_article
    Mcp::AiAgents::Presenter.article(article)
  end

  def tool_create_knowledge_article
    write_new(@args.slice('title', 'content'))
  end

  def tool_update_knowledge_article
    changes = @args.slice('title', 'content')
    raise Mcp::Tools::Error, 'Send title or content to change.' if changes.empty?

    articles.transaction do
      current = find_article(articles.lock)
      outdated!('article') unless Mcp::AiAgents::Presenter.article_revision(current) == @args['revision']

      own_waiting?(current) ? change_waiting(current, changes) : propose(current, changes)
    end
  end

  # Written by an external AI and not touched by a person since.
  def own_waiting?(item)
    item.source == 'mcp' && !item.active? && item.updated_by_id.nil?
  end

  def change_waiting(item, changes)
    item.update!(changes.merge(mcp_access: @access))
    Mcp::AiAgents::Presenter.article(item.reload)
  end

  def propose(item, changes)
    waiting = articles.where(replaces_id: item.id, active: false).order(:id).last
    if waiting
      raise Mcp::Tools::Error, "Article #{waiting.id} is already a new version of this one, waiting for an administrator. Read and change " \
                               'that one instead.'
    end

    # An article that only one agent reads goes on being only of that agent.
    write_new(item.slice(:title, :content, :crm_ai_agent_id).merge(changes), replaces: item)
  end

  def write_new(attributes, replaces: nil)
    if articles.where(source: 'mcp', active: false).count >= MAX_WAITING
      raise Mcp::Tools::Error, "There are already #{MAX_WAITING} articles of external AIs waiting for an administrator."
    end

    item = articles.create!(attributes.merge(source: 'mcp', active: false, mcp_access: @access, replaces: replaces))
    @target = { article_id: item.id }
    Mcp::AiAgents::Presenter.article(item.reload)
                            .merge(note: 'Saved turned off: the agents read it only after an administrator turns it on in Chatwoot.')
  end
end
