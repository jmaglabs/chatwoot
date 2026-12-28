# What someone of the team decides about the reply that the AI suggested to a comment.
class Instagram::Comments::SuggestionService
  pattr_initialize [:comment!, :user!]

  # Publishes the text, changed or not, and sends the direct of the automation. With Instagram asking to wait, it goes later.
  def approve(text)
    text = text.to_s.strip
    raise Instagram::Comments::Refused, :blank if text.blank?
    raise Instagram::Comments::Refused, :too_long if text.length > Instagram::Comments::ReplyService::MAX_LENGTH

    decide { |run| run.update!(ai_reply: text, needs_approval: false, approved_by: user) }
    Instagram::CommentAutomationJob.perform_now(comment)
    refuse_failed(comment.automation_run.reload)
  end

  def discard
    decide { |run| run.finish!('ai_discarded') }
    InstagramComment.broadcast(comment.inbox, comment.instagram_post_id)
  end

  private

  # Two people deciding at the same time: only one does.
  def decide
    run = comment.automation_run
    raise Instagram::Comments::Refused, :not_pending if run.nil?

    run.with_lock do
      raise Instagram::Comments::Refused, :not_pending unless run.status == 'to_approve'

      yield run
    end
  end

  # Nothing went out: the suggestion comes back, to try again.
  def refuse_failed(run)
    return if run.finished_at.nil? || run.error_code.nil?

    reason = run.error_code
    run.update!(finished_at: nil, error_code: nil, needs_approval: true, approved_by: nil) if run.direct_sent_at.nil?
    raise Instagram::Comments::Refused.new(reason, message: InstagramCommentAutomationPresenter.failure(reason))
  end
end
