# Files of the knowledge base: the same people as the articles.
class CrmKnowledgeFilePolicy < CrmKnowledgeItemPolicy
  def show?
    manager?
  end

  def download?
    manager?
  end

  def topics?
    manager?
  end

  def discard_topics?
    manager?
  end

  def confirm_topics?
    manager?
  end
end
