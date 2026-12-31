# Reads the next window of a file and saves its topics (Crm::Knowledge::Topics).
# Returns true while there is more to read.
class Crm::Knowledge::TopicsStep
  def initialize(file, token)
    @file = file
    @token = token
  end

  def perform
    draft = claim
    return false unless draft
    return fail_with('internal', draft) if draft['attempts'] > Crm::Knowledge::Topics::MAX_ATTEMPTS

    blocked = Crm::AiTeam.blocked_reason(@file.account)
    return fail_with(blocked.to_s, draft) if blocked

    read(draft)
  rescue ActiveRecord::RecordNotFound
    false # excluded while we were reading
  end

  private

  # Counts the attempt before the call: a window that keeps stopping the process is not paid for forever.
  def claim
    @file.with_lock do
      draft = current_draft
      next unless draft

      draft = draft.merge('attempts' => draft['attempts'].to_i + 1)
      @file.update!(topics_draft: draft)
      draft
    end
  end

  # nil when the person cancelled or started again meanwhile.
  def current_draft
    draft = @file.topics_draft
    draft if draft && draft['status'] == Crm::Knowledge::Topics::WORKING && draft['token'] == @token
  end

  def read(draft)
    lines = Crm::Knowledge::TopicLines.new(@file.text, table: @file.table?)
    return fail_with('empty', draft) if lines.size.zero?

    run = run_of(draft)
    reader = Crm::Knowledge::TopicReader.new(account: @file.account, lines: lines, name: @file.name, from: draft['next'].to_i)
    ok = CrmAiBackgroundRun.within(run) { reader.read }
    return fail_with(reader.problem, draft.merge('run_id' => run.id), run: run, stopped: reader.stopped?) unless ok

    keep(draft, reader, lines.size, run)
  end

  def run_of(draft)
    CrmAiBackgroundRun.find_by(id: draft['run_id'], account_id: @file.account_id, status: 'running') ||
      CrmAiBackgroundRun.create!(account: @file.account, kind: Crm::Knowledge::Topics::RUN_KIND, status: 'running', started_at: Time.current)
  end

  def keep(draft, reader, total, run)
    topics = draft['topics'] + reader.topics
    more = reader.next_line < total
    saved = @file.with_lock do
      next false unless current_draft

      status = more ? Crm::Knowledge::Topics::WORKING : Crm::Knowledge::Topics::READY
      @file.update!(topics_draft: draft.merge('status' => status, 'topics' => topics, 'next' => reader.next_line, 'total' => total,
                                              'attempts' => 0, 'run_id' => run.id))
      true
    end
    run.items_created += reader.topics.size
    return finish(run) unless more && saved

    run.save!
    true
  end

  def finish(run)
    run.items_processed = 1
    run.finish!
    false
  end

  # The file and what was already separated stay: trying again goes on from there.
  def fail_with(code, draft, run: nil, stopped: false)
    run ||= CrmAiBackgroundRun.find_by(id: draft['run_id'], account_id: @file.account_id, status: 'running')
    @file.with_lock { save_failure(draft, code) if current_draft }
    end_run(run, code, stopped) if run
    false
  end

  def save_failure(draft, code)
    @file.update!(topics_draft: draft.merge('status' => Crm::Knowledge::Topics::FAILED, 'failure' => code))
  end

  def end_run(run, code, stopped)
    if stopped
      # A run that already separated part of the file is not a skipped one.
      run.items_processed = 1 if run.items_created.positive?
      run.stop!(code)
      run.finish!
    else
      run.error_code = code
      run.finish!(error: true)
    end
  end
end
