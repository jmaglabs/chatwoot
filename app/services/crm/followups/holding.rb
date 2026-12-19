# Pausing and resuming a follow-up run by hand (part of Crm::Followups::Runner).
module Crm::Followups::Holding
  # Keeps an active run on hold. Returns false when it ended or is already paused.
  def pause!(user: nil, now: Time.current)
    locked(now) do
      next false if !run.active? || run.paused?

      run.paused_at = @now
      record(nil, 'paused', { user: user&.name }.compact)
      run.save!
    end
  end

  # Takes the run off hold with the time it still had to wait when it was
  # paused, so a long pause never turns into a message right away.
  def resume!(user: nil, now: Time.current)
    locked(now) do
      next false unless run.paused?

      give_back_wait
      record(nil, 'resumed', { user: user&.name }.compact)
      run.save!
      @after_commit << -> { Crm::Followups::AdvanceJob.perform_later(run.id) }
      true
    end
  end

  private

  # On hold (by a person or by the module) the run only waits at the next step.
  def go_on_after_reply(paused:)
    return wait_until(run.paused_at || @now) if paused || run.paused?

    process if runnable?
  end

  def give_back_wait
    run.wake_at = @now + [run.wake_at - run.paused_at, 0].max if run.wake_at.present?
    run.paused_at = nil
  end
end
