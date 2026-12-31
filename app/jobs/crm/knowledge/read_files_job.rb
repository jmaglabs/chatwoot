# Reads the files waiting in the knowledge base, one at a time for the whole
# installation: a lot of heavy files must not take the workers of the messages.
# Each run reads one file and calls the next. The schedule calls it too, to
# retry the ones that failed on our side or lost their job (also the ones whose
# topics stopped half way).
class Crm::Knowledge::ReadFilesJob < ApplicationJob
  queue_as :low

  LOCK = 'crm_knowledge_read_files'.freeze
  LOCK_TTL = 5.minutes

  def perform
    ran = Redis::LockManager.new.with_lock(LOCK, LOCK_TTL) do
      file = CrmKnowledgeFile.waiting.order(:read_attempts, :id).first
      Crm::Knowledge::FileImport.new(file).perform if file
    end
    self.class.perform_later if ran && CrmKnowledgeFile.waiting.exists?(read_attempts: 0)
    Crm::Knowledge::Topics.resume_stale
  end
end
