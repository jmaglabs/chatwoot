# Answers one comment with the automation of the inbox that fits it, if any. The direct goes first: the public reply
# often says "I sent it to you in the direct", so it does not go out when the direct did not.
class Instagram::Comments::AutomationService
  MAX_ATTEMPTS = 4
  RETRY_WAIT = 10.minutes
  # Only with the safety brakes of the inbox on (CrmSendGuard): one send at a time, so the caps are respected.
  LOCK_KEY = 'INSTAGRAM_COMMENT_AUTOMATION::%<inbox_id>s'.freeze
  LOCK_TTL = 1.minute
  LOCK_WAIT = 5.seconds

  pattr_initialize [:comment!]

  # Returns when to call it again, or nil when there is nothing else to do.
  def perform
    @run = comment.automation_run || start_run
    return if run.nil? || run.finished_at

    stopped = stop_reason
    return finish(stopped) if stopped

    within_brakes { send_answers }
  end

  private

  attr_reader :run

  delegate :inbox, to: :comment
  delegate :automation, to: :run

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

  def stop_reason
    return 'automation_off' if automation.enabled_at.nil?
    return 'answered_by_team' if comment.answered_at && run.direct_sent_at.nil?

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

    key = format(LOCK_KEY, inbox_id: inbox.id)
    try_again_at = LOCK_WAIT.from_now
    Redis::LockManager.new.with_lock(key, LOCK_TTL) do
      scheduler = Crm::Outbound::Scheduler.new(guard)
      try_again_at = scheduler.allowed_now? ? yield : scheduler.delivery_time
    end
    try_again_at
  end

  def send_answers
    send_direct if automation.direct_text && run.direct_sent_at.nil?
    send_public_reply if automation.public_replies.any? && !comment.live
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

  # Marked before it is sent: a job that is cut and starts again does not reply twice.
  def send_public_reply
    return if run.public_replied_at

    run.update!(public_replied_at: Time.current)
    text = automation.fill(automation.public_replies.sample, comment.username.to_s)
    Instagram::Comments::ReplyService.new(comment: comment).perform(text)
  rescue Instagram::Comments::Refused, Instagram::GraphClient::Error
    run.update!(public_replied_at: nil)
    raise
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
