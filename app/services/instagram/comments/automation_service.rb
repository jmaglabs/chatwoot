# Answers one comment with the automation of the inbox that fits it, if any. The direct goes first: the public reply
# often says "I sent it to you in the direct", so it does not go out when the direct did not.
class Instagram::Comments::AutomationService
  MAX_ATTEMPTS = 4
  RETRY_WAIT = 10.minutes
  # Only with the safety brakes of the inbox on (CrmSendGuard): one send at a time, so the caps are respected.
  LOCK_KEY = 'INSTAGRAM_COMMENT_AUTOMATION::%<inbox_id>s'.freeze
  LOCK_TTL = 1.minute
  LOCK_WAIT = 5.seconds
  # Instagram may tell the same comment again while it is being answered.
  COMMENT_LOCK_KEY = 'INSTAGRAM_COMMENT_AUTOMATION::COMMENT::%<comment_id>s'.freeze
  COMMENT_LOCK_TTL = 10.minutes
  COMMENT_LOCK_WAIT = 1.minute

  pattr_initialize [:comment!]

  # Returns when to call it again, or nil when there is nothing else to do.
  def perform
    one_at_a_time(format(COMMENT_LOCK_KEY, comment_id: comment.id), COMMENT_LOCK_TTL, COMMENT_LOCK_WAIT) do
      comment.reload
      answer
    end
  end

  private

  attr_reader :run

  delegate :inbox, to: :comment
  delegate :automation, to: :run

  def answer
    @run = comment.automation_run || start_run
    return if run.nil? || run.finished_at || run.needs_approval

    return within_brakes { send_answers } if ready?

    # The suggestion, or that it was left to the team.
    InstagramComment.broadcast(inbox, comment.instagram_post_id) if automation.ai?
    nil
  end

  # Returns what the block returns, or when to try again if someone else is at it.
  def one_at_a_time(key, ttl, wait)
    try_again_at = wait.from_now
    Redis::LockManager.new.with_lock(key, ttl) { try_again_at = yield }
    try_again_at
  end

  def start_run
    automation = InstagramCommentAutomation.for(comment) if answerable?
    return if automation.nil? || send_stop_reason

    # Two comments of the same person at the same time: only one is answered.
    automation.with_lock do
      next if automation.already_answered?(comment)

      automation.runs.create!(account_id: comment.account_id, instagram_comment: comment, person_external_id: comment.from_external_id)
    end
  rescue ActiveRecord::RecordNotUnique
    nil
  end

  def answerable?
    comment.awaiting_reply? && !comment.anonymized? && comment.parent_external_id.nil? && comment.from_external_id.present?
  end

  def ready?
    stopped = stop_reason || ai_stop_reason
    finish(stopped) if stopped
    !(stopped || run.needs_approval)
  end

  # Writing takes a while: what changed in the meantime comes first.
  def ai_stop_reason
    return unless automation.ai? && run.ai_reply.nil?

    reason = Instagram::Comments::AiReply.new(run: run).perform
    [comment, run].each(&:reload)
    stop_reason || reason
  end

  # What someone approved goes even with the automation off.
  def stop_reason
    return 'automation_off' if automation.enabled_at.nil? && run.approved_by_id.nil?
    return 'answered_by_team' if comment.answered_at && run.direct_sent_at.nil?
    return 'not_repliable' if comment.hidden || comment.deleted_at

    send_stop_reason
  end

  def send_stop_reason
    return Crm::SendStop::ACCOUNT_PAUSED if CrmSendSetting.paused?(comment.account_id)

    contact = inbox.contact_inboxes.find_by(source_id: comment.from_external_id)&.contact
    return if contact.nil?
    return Crm::SendStop::CONTACT_BLACKLISTED if ContactBlacklist.blocked?(contact)

    Crm::SendStop::CONTACT_OPTED_OUT if CrmContactOptOut.opted_out?(contact)
  end

  def within_brakes
    guard = CrmSendGuard.find_by(inbox_id: inbox.id, enabled: true)
    return yield if guard.nil?

    one_at_a_time(format(LOCK_KEY, inbox_id: inbox.id), LOCK_TTL, LOCK_WAIT) do
      scheduler = Crm::Outbound::Scheduler.new(guard)
      scheduler.allowed_now? ? yield : scheduler.delivery_time
    end
  end

  def send_answers
    send_direct if run.direct_pending?
    send_public_reply(public_text) if public_text && !comment.live
    finish
  rescue Instagram::Comments::Refused => e
    finish(e.reason)
  rescue Instagram::GraphClient::Error => e
    try_later(e.kind) || finish(e.kind)
  end

  def send_direct
    text = automation.fill(automation.direct_text, comment.username.to_s)
    message = Instagram::Comments::PrivateReplyService.new(comment: comment).perform(text, buttons: automation.direct_buttons)
    run.update!(direct_sent_at: Time.current, conversation: message.conversation)
    count_direct(message)
  end

  # Counts in the caps of the inbox and tells in the message where it came from.
  def count_direct(message)
    CrmOutboundMessage.create!(account_id: message.account_id, inbox_id: message.inbox_id, conversation: message.conversation, message: message,
                               content: message.content, source_type: 'instagram_comment', source_id: run.id, status: :sent,
                               scheduled_at: Time.current, sent_at: Time.current)
  end

  def public_text
    run.ai_reply || automation.public_replies.sample
  end

  # Marked before it is sent: a job that is cut and starts again does not reply twice.
  def send_public_reply(text)
    return unless claim_public_reply

    Instagram::Comments::ReplyService.new(comment: comment, user: run.approved_by).perform(automation.fill(text, comment.username.to_s))
  rescue Instagram::Comments::Refused, Instagram::GraphClient::Error
    run.update!(public_replied_at: nil)
    raise
  end

  def claim_public_reply
    InstagramCommentAutomationRun.where(id: run.id, public_replied_at: nil)
                                 .update_all(public_replied_at: Time.current).positive? && run.reload # rubocop:disable Rails/SkipsModelValidations
  end

  def try_later(reason)
    return unless reason == :rate_limited && run.attempts < MAX_ATTEMPTS

    run.update!(attempts: run.attempts + 1, error_code: reason)
    (RETRY_WAIT * run.attempts).from_now
  end

  def finish(error_code = nil)
    run.finish!(error_code)
    nil
  end
end
