# Files of the knowledge base: administrators only, like the articles.
class CrmKnowledgeFilePolicy < CrmKnowledgeItemPolicy
  def show?
    administrator?
  end

  def download?
    administrator?
  end
end
