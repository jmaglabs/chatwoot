# Reads one file of the knowledge base and saves its text in pieces, or the
# reason it could not be read. No AI is used here; a file that was read waits
# for its topics (Crm::Knowledge::Topics).
class Crm::Knowledge::FileImport
  MAX_ATTEMPTS = 3
  BATCH = 200

  def initialize(file)
    @file = file
  end

  # A file that stopped the process (deploy, memory) comes back here, but not
  # forever. The log never gets the error message: it may have text of the file.
  def perform
    return @file.fail_with('internal') if @file.read_attempts >= MAX_ATTEMPTS

    @file.increment!(:read_attempts) # rubocop:disable Rails/SkipsModelValidations
    result = @file.file.open { |copy| Crm::Knowledge::IsolatedReader.new(copy.path, @file.kind).read }
    save(result)
    Crm::Knowledge::Topics.enqueue(@file)
  rescue ActiveRecord::RecordNotFound
    nil # excluded while we were reading
  rescue StandardError => e
    Rails.logger.error("[Crm::Knowledge::FileImport] file #{@file.id}: #{e.class}")
    @file.fail_with('internal') if @file.read_attempts >= MAX_ATTEMPTS
  end

  private

  def save(result)
    @file.with_lock do
      next @file.fail_with(result[:error]) if result[:error]

      save_chunks(result[:text])
      @file.update!(status: CrmKnowledgeFile::REVIEW, topics_draft: Crm::Knowledge::Topics.new_draft,
                    chars: result[:text].length, pages: result[:pages], image_pages: result[:image_pages])
    end
  end

  def save_chunks(text)
    @file.chunks.delete_all
    rows = Crm::Knowledge::Chunker.new(text, table: @file.table?).chunks.each_with_index.map do |chunk, position|
      chunk.merge(account_id: @file.account_id, crm_knowledge_file_id: @file.id, position: position)
    end
    rows.each_slice(BATCH) { |batch| CrmKnowledgeChunk.insert_all!(batch) } # rubocop:disable Rails/SkipsModelValidations
    CrmKnowledgeChunk.index_words(@file)
  end
end
