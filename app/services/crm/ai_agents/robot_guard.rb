# Notices, without any AI call, that what answers the AI is another robot, so
# that two machines never keep talking to each other. Crm::AiAgents::Responder
# asks it before each answer and then passes the conversation to the team.
#
# It never counts how many answers the conversation had: a person may talk for
# as long as they want. Only two signs count, always over several rounds (we
# write, the contact answers):
# - the same text again and again although the AI answered in between:
#   REPEATS_QUICK times, or almost the same text, when most came within QUICK
#   seconds; else REPEATS times and exactly the same, because a customer may ask
#   the same about order 1001, 1002, 1003... Short texts ("ok", "sim", a
#   greeting) never count;
# - FAST_ROUNDS rounds in a row answered in a few seconds with texts nobody
#   types in that time.
#
# The model notices what these signs do not (Crm::AiAgents::UnwantedContact).
#
# entries: { role: 'user' or 'assistant', text:, at: }, oldest first. Without
# at (the test screen), only the repetition counts.
class Crm::AiAgents::RobotGuard
  Signal = Struct.new(:kind, :times) do
    # What led to it, for the team.
    def summary(account)
      Crm::AiAgents.in_account_language(account) { I18n.t("crm_ai_agents.handoff.robot_signs.#{kind}", count: times) }
    end
  end
  Round = Struct.new(:texts, :quick, :fast)

  MESSAGES = 60
  WINDOW = 2.hours
  # Below this a text is what people also repeat.
  REPEAT_CHARS = 25
  # Part of the words two texts share to be almost the same: one word apart from 13 words on (a time, a protocol number).
  ALMOST = 0.92
  QUICK = 10.seconds
  REPEATS_QUICK = 4
  REPEATS = 6
  FAST = 15.seconds
  FAST_CHARS = 40
  # A person types up to 10 characters per second and speaks about 15.
  FAST_CHARS_PER_SECOND = 20
  FAST_ROUNDS = 8

  # Only what came after the team last gave the conversation back to the AI.
  def self.for(conversation, up_to_id:)
    released_at = CrmAiHandoff.where(conversation_id: conversation.id, status: 'released').maximum(:released_at)
    scope = conversation.messages.where(private: false, message_type: %i[incoming outgoing], id: ..up_to_id)
    scope = scope.where('messages.created_at > ?', released_at) if released_at
    messages = scope.reorder(id: :desc).limit(MESSAGES).to_a.reverse
    new(messages.map { |message| { role: message.incoming? ? 'user' : 'assistant', text: message.content, at: message.created_at } })
  end

  def initialize(entries)
    last_at = entries.last&.fetch(:at, nil)
    @entries = last_at ? entries.select { |entry| entry[:at] > last_at - WINDOW } : entries
  end

  # The sign found, or nil: when in doubt the AI goes on answering.
  def signal
    return if rounds.empty?

    repeated || too_fast
  end

  private

  # What the contact wrote each time, after what we wrote.
  def rounds
    @rounds ||= begin
      groups = @entries.chunk_while { |before, after| before[:role] == after[:role] }.to_a
      [nil, *groups].each_cons(2).filter_map { |ours, theirs| round(ours, theirs) if theirs.first[:role] == 'user' }
    end
  end

  def round(ours, theirs)
    answered = theirs.first
    # Since the first of our bubbles: a person may start to write as soon as they read it.
    since_first = seconds_between(ours&.first, answered)
    since_last = seconds_between(ours&.last, answered)
    Round.new(theirs.map { |entry| plain(entry[:text]) }.select { |text| text.length >= REPEAT_CHARS }.uniq,
              since_last.present? && since_last <= QUICK,
              since_first.present? && since_first <= FAST && inhuman?(answered[:text].to_s.squish.length, since_first))
  end

  def seconds_between(before, after)
    after[:at] - before[:at] if before && before[:at] && after[:at]
  end

  def inhuman?(chars, seconds)
    chars >= [FAST_CHARS, seconds * FAST_CHARS_PER_SECOND].max
  end

  def repeated
    times = rounds.last.texts.filter_map { |text| quick_repeats(text) || slow_repeats(text) }.first
    Signal.new(:repeated, times) if times
  end

  # The first one of the series may have come before the AI, or with time.
  def quick_repeats(text)
    same = rounds.select { |round| round.texts.any? { |other| almost_same?(text, other) } }
    same.size if same.size >= REPEATS_QUICK && same.count(&:quick) >= REPEATS_QUICK - 1
  end

  def slow_repeats(text)
    times = rounds.count { |round| round.texts.include?(text) }
    times if times >= REPEATS
  end

  def too_fast
    Signal.new(:too_fast, FAST_ROUNDS) if rounds.size >= FAST_ROUNDS && rounds.last(FAST_ROUNDS).all?(&:fast)
  end

  def almost_same?(one, other)
    return true if one == other

    words, other_words = [one, other].map { |text| text.split.uniq }
    2.0 * (words & other_words).size / (words.size + other_words.size) >= ALMOST
  end

  # Without accents, punctuation, emojis or capitals.
  def plain(text)
    text.to_s.unicode_normalize(:nfd).gsub(/\p{M}/, '').downcase.gsub(/[^\p{L}\p{N}]+/, ' ').strip
  end
end
