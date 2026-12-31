# Separates a file of the knowledge base into topics, one window of it per run (Crm::Knowledge::TopicsStep).
class Crm::Knowledge::TopicsJob < ApplicationJob
  queue_as :low

  LOCK_TTL = 6.minutes
  RETRY_IN = 1.minute

  def perform(file_id, token)
    file = CrmKnowledgeFile.find_by(id: file_id)
    return unless file

    more = false
    locked = Redis::LockManager.new.with_lock("crm_knowledge_topics:#{file_id}", LOCK_TTL) do
      more = Crm::Knowledge::TopicsStep.new(file, token).perform
    end
    # A job that was cancelled may still be reading: this one waits its turn instead of being lost.
    return self.class.set(wait: RETRY_IN).perform_later(file_id, token) if !locked && Crm::Knowledge::Topics.waiting?(file.topics_draft, token)

    self.class.perform_later(file_id, token) if more
  end
end
