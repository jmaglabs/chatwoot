# Writes and publishes the replies of a run of "Responder todos com IA" (Instagram::Comments::ReplyAll), a few at a time,
# and queues itself again until none is left, an administrator stops it, the cost gets to its ceiling or nothing more can
# be written or sent. Each thread is taken before the AI is asked: a job that fails or is cut never replies twice.
class Instagram::Comments::ReplyAllJob < ApplicationJob
  queue_as :low

  BATCH = 5
  PAUSE = 10.seconds
  SLOW_DOWN = 60.seconds
  MAX_SLOW_DOWNS = 10

  def perform(run_id)
    @run = CrmAiBackgroundRun.find_by(id: run_id, kind: Instagram::Comments::ReplyAll::KIND, status: 'running')
    work if @run
  rescue StandardError => e
    @run&.with_lock { @run.finish!(error: e) if @run.status == 'running' }
    raise
  end

  private

  def work
    @inbox = Inbox.find_by(id: @run.details['inbox_id'], account_id: @run.account_id)
    return finish unless @inbox

    @replies = Instagram::Comments::ReplyAll.new(@run.account, inbox: @inbox)
    targets = @replies.next_targets(@run, BATCH)
    return finish if targets.empty?

    outcome = CrmAiBackgroundRun.within(@run) { answer_all(targets) }
    broadcast(targets)
    self.class.set(wait: outcome == :slow_down ? SLOW_DOWN : PAUSE).perform_later(@run.id) unless outcome == :stopped
  end

  # nil, :slow_down or :stopped.
  def answer_all(targets)
    targets.each do |target|
      reason = halt_reason
      return stop(reason) if reason

      outcome = locked(target) { answer(target) }
      return outcome if outcome
    end
    nil
  end

  # What may have changed since the confirmation.
  def halt_reason
    return CrmAiBackgroundRun::CANCELLED unless running?
    return 'off' unless @replies.agent.reload.enabled?
    return 'send_paused' if CrmSendSetting.paused?(@run.account_id)

    'cost_cap' if over_cap?
  end

  # The same lock as the automations: only one of them answers a comment.
  def locked(target)
    outcome = nil
    key = format(Instagram::Comments::AutomationService::COMMENT_LOCK_KEY, comment_id: target.id)
    taken = Redis::LockManager.new.with_lock(key, Instagram::Comments::AutomationService::COMMENT_LOCK_TTL) { outcome = yield }
    taken ? outcome : record(target)
  end

  def answer(target)
    comments = @replies.waiting_comments(target, @run.details['max_id'])
    # Somebody answered it or took it in the meantime.
    return record(target) unless comments.any? { |comment| comment.id == target.id } && claim(comments)
    return leave_to_person(target, comments, 'contact_blocked') if contact_blocked?(comments)

    write(target, comments)
  rescue ActiveRecord::ActiveRecordError => e
    # About this thread only: it is not asked again.
    Rails.logger.error("[InstagramComments] reply to comment #{target.id} not saved (#{e.class})")
    mark(comments, 'failed') if comments
    record(target, failed: true)
  end

  def write(target, comments)
    written = @replies.writer_for(target, comments).perform
    return send_reply(target, comments, written.reply) unless written.note
    return no_answer(comments, written.result) if written.result && try_again?(written.result)

    leave_to_person(target, comments, written.note, problem: written.result&.problem)
  end

  # Not about this comment: the AI is blocked, refused the account or asks to slow down.
  def try_again?(result)
    result.stops_reading? || result.error_code == 'rate_limited'
  end

  def no_answer(comments, result)
    release(comments)
    result.stops_reading? ? stop(result.problem) : slow_down
  end

  def send_reply(target, comments, text)
    unless running?
      release(comments)
      return :stopped
    end

    # A person may have answered while the AI wrote.
    if target.reload.awaiting_reply?
      Instagram::Comments::ReplyService.new(comment: target, user: nil).perform(text)
      mark(comments, nil)
      record(target, answered: true, streak: true)
    else
      mark(comments, nil)
      record(target)
    end
  rescue Instagram::Comments::Refused
    not_sent(target, comments, 'send_failed')
  rescue Instagram::GraphClient::Error => e
    send_error(target, comments, e)
  rescue ActiveRecord::ActiveRecordError => e
    # It may have been published and not saved here: never sent again.
    Rails.logger.error("[InstagramComments] reply to comment #{target.id} sent but not saved (#{e.class})")
    not_sent(target, comments, 'unconfirmed')
  end

  def send_error(target, comments, error)
    case error.kind
    # About the inbox: nothing else would go. Nothing was published, so the comment may be tried another time.
    when :disconnected, :permission, :rate_limited
      release(comments)
      stop(error.kind == :rate_limited ? 'network_limit' : "network_#{error.kind}")
    when :no_answer
      not_sent(target, comments, 'unconfirmed')
    else
      Instagram::Comments::ModerationService.new(comment: target).forget_if_gone if error.kind == :gone
      not_sent(target, comments, 'send_failed')
    end
  end

  def not_sent(target, comments, note)
    mark(comments, note)
    record(target, failed: true, streak: true, problem: note)
  end

  def leave_to_person(target, comments, note, problem: nil)
    mark(comments, note)
    failed = note == 'failed'
    record(target, for_you: !failed, failed: failed, streak: note != 'contact_blocked' && note != 'no_text', problem: problem)
  end

  # Taken before the AI is asked.
  def claim(comments)
    InstagramComment.where(id: comments.map(&:id), ai_tried_at: nil)
                    .update_all(ai_tried_at: Time.current, ai_note: InstagramComment::AI_WORKING).positive? # rubocop:disable Rails/SkipsModelValidations
  end

  def release(comments)
    InstagramComment.where(id: comments.map(&:id)).update_all(ai_tried_at: nil, ai_note: nil) # rubocop:disable Rails/SkipsModelValidations
  end

  def mark(comments, note)
    InstagramComment.where(id: comments.map(&:id)).update_all(ai_note: note) # rubocop:disable Rails/SkipsModelValidations
  end

  def contact_blocked?(comments)
    people = comments.filter_map(&:from_external_id).uniq
    @inbox.contact_inboxes.where(source_id: people).includes(:contact).filter_map(&:contact).any? do |contact|
      CrmContactAiBlock.blocked?(contact.id) || ContactBlacklist.blocked?(contact) || CrmContactOptOut.opted_out?(contact)
    end
  end

  # One thread done. streak: whether it says something about the AI or the network answering (Crm::Ai::FailureStreak).
  # Returns nil to go on.
  def record(target, answered: false, for_you: false, failed: false, streak: false, problem: nil) # rubocop:disable Metrics/ParameterLists
    nothing_goes = false
    going_on = update_run do
      @run.items_processed += 1
      @run.items_created += 1 if answered
      @run.details['cursor'] = target.id
      @run.add_detail(:for_you) if for_you
      @run.add_detail(:failed) if failed
      nothing_goes = Crm::Ai::FailureStreak.new(@run).add(problem) if streak
    end
    return :stopped unless going_on

    stop(Crm::Ai::FailureStreak::REASON) if nothing_goes
  end

  def slow_down
    going_on = update_run { @run.add_detail(:slow_downs) }
    return :stopped unless going_on

    @run.details['slow_downs'] > MAX_SLOW_DOWNS ? stop(Crm::Ai::FailureStreak::REASON) : :slow_down
  end

  # Under a lock: an administrator may stop it at the same time. What was done is counted anyway; false when they did.
  def update_run
    @run.with_lock do
      yield
      @run.save!
      @run.status == 'running'
    end
  end

  def running?
    CrmAiBackgroundRun.exists?(id: @run.id, status: 'running')
  end

  def over_cap?
    cap = @run.details['cap_cents'].to_f
    cap.positive? && @run.usages.sum(:cost_cents).to_f >= cap
  end

  def stop(reason)
    finish(reason)
    :stopped
  end

  def finish(reason = nil)
    @run.with_lock do
      next unless @run.status == 'running'

      @run.stop!(reason) if reason
      @run.finish!
    end
  end

  def broadcast(targets)
    targets.map(&:instagram_post_id).uniq.each { |post_id| InstagramComment.broadcast(@inbox, post_id) }
  end
end
