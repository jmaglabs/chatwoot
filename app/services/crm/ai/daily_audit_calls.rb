# How Crm::Ai::DailyAudit rates a call that has a recording and no text: the recording is transcribed
# first (Crm::Ai::CallText, a paid call of its own that takes a place of the batch, not of the daily limit)
# and then read like any other. The text stays in the call, so a run cut short does not pay for it again.
#
# A recording that gives no text (nobody speaks, too long, no AI of the account hears audio) leaves the
# call with its data and the reason. A key that refuses audio is not asked again in this run (AUDIO_REFUSED:
# the day it happened): the calls that have a text are still rated, with the main AI, and the day is left
# for the next round (Crm::Ai::DailyRound).
module Crm::Ai::DailyAuditCalls
  AUDIO_REFUSED = 'audio_refused'.freeze

  private

  # The same answer of #rate: false when the run stops here.
  def hear(subject)
    return leave_for_later(subject) if audio_refused?

    @heard += 1
    failed = subject.call_text.transcribe
    return not_heard(subject, failed) if failed

    subject.lines = subject.call_text.lines
    subject.lines.empty? ? save_call_data(subject, Crm::Ai::CallText::NO_SPEECH) : read(subject)
  rescue Crm::Ai::MediaError => e
    save_call_data(subject, e.code)
  end

  def not_heard(subject, result)
    return halt(result.problem) if result.blocked?

    @audio_refused = result.refused?
    return leave_for_later(subject) if result.refused?

    save_unrated(subject, Crm::Ai::DailyAuditReviews::NO_ANSWER)
    streak.add(result.problem) ? halt(Crm::Ai::FailureStreak::REASON) : true
  end

  def leave_for_later(subject)
    @run.details[AUDIO_REFUSED] = @date.iso8601 if @run
    save_unrated(subject, AUDIO_REFUSED)
    true
  end

  def audio_refused?
    @audio_refused || @run&.details&.key?(AUDIO_REFUSED)
  end
end
