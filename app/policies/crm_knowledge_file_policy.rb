# Files of the knowledge base: the same people as the articles.
class CrmKnowledgeFilePolicy < CrmKnowledgeItemPolicy
  def show?
    manager?
  end

  def download?
    manager?
  end
end
