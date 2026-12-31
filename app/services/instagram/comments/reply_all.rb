# "Responder todos com IA" of the page "Comentários": how many comments of the inbox wait for a reply, about how much the
# AI costs to write them, and the run that writes and publishes them after an administrator confirms
# (CrmAiBackgroundRun, kind 'comment_replies', in Uso da IA > Em segundo plano). One run at a time per account.
#
# One reply per thread, to its newest comment waiting: a reply of the account answers the whole thread. None is tried
# twice (instagram_comments.ai_tried_at), and a thread with something left for a person stays with the person.
#
#   details: total (threads confirmed), cap_cents, inbox_id, max_id (nothing that came after the confirmation), cursor
#            (the id of the last thread done: newest first), for_you, failed, stopped_*.
class Instagram::Comments::ReplyAll
  KIND = 'comment_replies'.freeze
  # The run stops when it costs more than this times the estimate, and never for less than a cent above it.
  CAP = 1.5
  CAP_MARGIN_CENTS = 1
  SAMPLE = 5
  # Usual length of a reply, with its JSON.
  OUTPUT_TOKENS = 150
  THREAD = 'COALESCE(instagram_comments.parent_external_id, instagram_comments.external_id)'.freeze

  def initialize(account, inbox: nil)
    @account = account
    @inbox = inbox
  end

  def agent
    @agent ||= InstagramCommentAgent.for(@account)
  end

  def estimate(count = targets.count)
    total = count.zero? ? 0 : (per_reply_cents * count).to_f.round(4)
    remaining = Crm::Ai::Budget.new(@account).remaining_cents&.to_f
    { count: count, comments: eligible.count, left_out: awaiting.count - eligible.count, total_cents: total,
      cap_cents: [total * CAP, total + CAP_MARGIN_CENTS].max.round(4), remaining_cents: remaining,
      over_budget: !remaining.nil? && total > remaining, model: main_ai.model, problem: problem }
  end

  # Why nothing can be written now (a code), or nil.
  def problem
    return 'agent_off' unless agent.enabled?
    return 'send_paused' if CrmSendSetting.paused?(@account)

    # The same checks as the other automatic writing of the account: the switch, the key and the budget.
    GoogleBusiness::AiStatus.new(@account).problem
  end

  # count: the threads the person saw and confirmed; never more than that. nil when a run is already going or there is
  # nothing to do.
  def start!(count)
    run = @account.with_lock do
      total = [count, targets.count].min
      next if total < 1 || current || problem

      CrmAiBackgroundRun.create!(
        account: @account, kind: KIND, status: 'running', started_at: Time.current,
        details: { 'total' => total, 'cap_cents' => estimate(total)[:cap_cents], 'inbox_id' => @inbox.id, 'max_id' => eligible.maximum(:id) }
      )
    end
    Instagram::Comments::ReplyAllJob.perform_later(run.id) if run
    run
  end

  def cancel!
    run = current
    run&.with_lock { finish(run, CrmAiBackgroundRun::CANCELLED) if run.status == 'running' }
  end

  def finish(run, reason = nil)
    run.stop!(reason) if reason
    run.finish!
  end

  def current
    runs.where(status: 'running', updated_at: CrmAiBackgroundRun::STALE_AFTER.ago..).first
  end

  # The run going on, else the last one of the past day.
  def latest
    current || runs.where(started_at: 1.day.ago..).first
  end

  # The next threads of a run, as the comment each one replies to.
  def next_targets(run, limit)
    left = run.details['total'].to_i - run.items_processed
    scope = targets(run.details['max_id'])
    scope = scope.where(id: ...run.details['cursor']) if run.details['cursor']
    scope.includes(:instagram_post, :inbox).order(id: :desc).limit(left.clamp(0, limit)).to_a
  end

  # The comments of the thread of the target that the reply answers, oldest first.
  def waiting_comments(target, max_id = nil)
    eligible(max_id).where("#{THREAD} = ?", target.thread_external_id).order(:commented_at, :id).to_a
  end

  def writer_for(target, waiting)
    earlier = InstagramComment.kept.where(inbox_id: target.inbox_id, hidden: false, commented_at: ..target.commented_at)
                              .in_thread(target.thread_external_id).where.not(id: waiting.map(&:id)).order(:commented_at, :id).to_a
    Instagram::Comments::AgentReply.for_thread(agent, waiting, earlier: earlier)
  end

  def self.payload(run)
    return if run.nil?

    details = run.details
    { inbox_id: details['inbox_id'], status: run.display_status, total: details['total'].to_i, processed: run.items_processed,
      answered: run.items_created, for_you: details['for_you'].to_i, failed: details['failed'].to_i,
      waiting: waiting_for_a_person(run), stopped: run.stopped_code, skip_reason: run.skip_reason, error_code: run.error_code,
      cost_cents: cost_of(run), finished_at: run.finished_at&.to_i }
  end

  # While it goes, what its calls cost so far.
  def self.cost_of(run)
    (run.status == 'running' ? run.usages.sum(:cost_cents) : run.cost_cents).to_f
  end

  # The comments this run left for a person that still wait.
  def self.waiting_for_a_person(run)
    InstagramComment.where(account_id: run.account_id, inbox_id: run.details['inbox_id'], ai_tried_at: run.started_at..).needs_person.count
  end

  private

  def runs
    CrmAiBackgroundRun.where(account_id: @account.id, kind: KIND).order(id: :desc)
  end

  def awaiting
    InstagramComment.awaiting_reply.where(account_id: @account.id, inbox_id: @inbox&.id)
  end

  # Waiting and never tried: without the ones of a live, of anonymized people, on their way in an automation or of a
  # thread that already waits for a person or where an automation may have replied.
  def eligible(max_id = nil)
    scope = awaiting.where(live: false, ai_tried_at: nil)
                    .where('instagram_comments.from_external_id IS NULL OR instagram_comments.from_external_id NOT LIKE ?',
                           "#{InstagramComment::ANONYMIZED_PREFIX}%")
                    .where.not(id: automation_runs.where(finished_at: nil).select(:instagram_comment_id))
                    .where("#{THREAD} NOT IN (?)", awaiting.needs_person.select(Arel.sql(THREAD)))
                    .where("#{THREAD} NOT IN (?)", unconfirmed_threads)
    max_id ? scope.where(id: ..max_id) : scope
  end

  def automation_runs
    InstagramCommentAutomationRun.where(account_id: @account.id)
  end

  # The network did not answer an automation: its reply may be out, so none is sent on top of it.
  def unconfirmed_threads
    InstagramComment.where(account_id: @account.id, inbox_id: @inbox&.id,
                           id: automation_runs.where(error_code: 'no_answer').select(:instagram_comment_id))
                    .select(Arel.sql(THREAD))
  end

  # The newest of each thread.
  def targets(max_id = nil)
    newest = eligible(max_id).select(Arel.sql("DISTINCT ON (#{THREAD}) instagram_comments.id"))
                             .order(Arel.sql("#{THREAD}, instagram_comments.commented_at DESC, instagram_comments.id DESC"))
    InstagramComment.where(id: newest)
  end

  def main_ai
    @main_ai ||= Crm::Ai::AccountProvider.without_agent(@account)
  end

  def per_reply_cents
    @per_reply_cents ||= begin
      sample = targets.includes(:instagram_post, :inbox).order(id: :desc).limit(SAMPLE)
                      .map { |target| writer_for(target, waiting_comments(target)).input_chars }
      chars_per_token = Crm::Ai::ReadingTokens::TEXT_CHARS.fetch(main_ai.provider.to_s, Crm::Ai::ReadingTokens::OTHER_TEXT_CHARS)
      input = sample.sum / (sample.size.nonzero? || 1) / chars_per_token
      Crm::Ai::Pricing.estimate_cents(model: main_ai.model, input_tokens: input.round,
                                      output_tokens: OUTPUT_TOKENS + main_ai.options.reasoning_tokens)
    end
  end
end
