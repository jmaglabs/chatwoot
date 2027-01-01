# Saves what the AI did in a call (TwilioVoice::Ai::Session), once:
#   - details['ai'] of the call: outcome, reason, summary, seconds, cost and latency (read by TwilioVoice::Ai::Done
#     and by the reports);
#   - one CrmAiUsage row (feature voice_call), so the cost shows in "Uso da IA" and counts in the monthly budget;
#   - a private note in the conversation with what was said, written by the AI agent's bot;
#   - taking a message after a transfer nobody answered (TwilioVoice::Ai::Message): message_taken in details['ai'],
#     and the note carries the message; the call was already passed on, so no new handoff;
#   - for a transfer or a failure, the AI handoff of the conversation (Crm::AiAgents::Handoff: assigns the
#     configured team/agent and pauses the AI there), so the call rings the agents with the summary at hand.
# The transcript is saved only in the conversation note, never in the call or the usage row.
class TwilioVoice::Ai::Finisher
  FEATURE = 'voice_call'.freeze
  PROVIDER = 'openai'.freeze
  HANDOFF_REASONS = { 'customer_asked' => 'customer_asked', 'ai_unavailable' => 'ai_unavailable' }.freeze
  NOTE_SOURCE_PREFIX = 'twilio_voice_ai_'.freeze
  MAX_NOTE = 20_000

  # The AI did not take the stream (token, setup or provider problem): the call rings the agents.
  def self.refused(call, code)
    call.with_lock do
      ai = call.details['ai'].to_h
      next if ai['finished_at']

      call.update!(details: call.details.merge('ai' => ai.merge('state' => 'finished', 'outcome' => 'failed',
                                                                'reason' => 'ai_unavailable', 'error_code' => code.to_s,
                                                                'finished_at' => Time.current.to_i)))
    end
  end

  def initialize(call:, setup:, session:)
    @call = call
    @setup = setup
    @session = session
  end

  def perform
    return unless save_result

    record_usage
    add_note
    hand_off if !@setup.message? && %w[handoff failed].include?(@session.outcome)
  end

  private

  def outcome
    @session.outcome || 'failed'
  end

  def save_result
    @call.with_lock do
      ai = @call.details['ai'].to_h
      next false if ai['finished_at']

      @call.update!(details: @call.details.merge('ai' => ai.merge(result)))
      true
    end
  end

  def result
    latencies = @session.latencies_ms
    { 'state' => 'finished', 'outcome' => outcome, 'reason' => @session.reason, 'summary' => @session.summary,
      'error_code' => @session.error_code, 'seconds' => @session.seconds, 'cost_cents' => @session.cost_cents.to_f.round(4),
      'model' => @setup.model, 'greeting_ms' => @session.greeting_ms, 'turns' => latencies.size,
      'latency_ms_avg' => latencies.any? ? (latencies.sum / latencies.size) : nil, 'latency_ms_max' => latencies.max,
      'message_taken' => (true if @setup.message? && outcome == 'ended'), 'finished_at' => Time.current.to_i }.compact
  end

  def record_usage
    CrmAiUsage.create!(account_id: @call.account_id, conversation_id: @call.conversation_id, feature: FEATURE, provider: PROVIDER,
                       model: @setup.model, status: @session.error_code ? 'error' : 'ok', error_code: @session.error_code,
                       input_tokens: @session.input_tokens, output_tokens: @session.output_tokens,
                       cost_cents: @session.cost_cents, latency_ms: average_latency,
                       source_type: 'CrmAiAgent', source_id: @setup.agent&.id)
  end

  def average_latency
    latencies = @session.latencies_ms
    latencies.sum / latencies.size if latencies.any?
  end

  def add_note
    bot = @setup.agent&.agent_bot
    return if bot.nil? || @call.conversation.nil? || @session.transcript.empty?

    Messages::MessageBuilder.new(bot, @call.conversation, { content: note_text, private: true, message_type: :outgoing,
                                                            source_id: "#{NOTE_SOURCE_PREFIX}#{@call.id}",
                                                            machine_written: true }).perform
  end

  def note_text
    I18n.with_locale(TwilioVoice::Notifier.new(@call).locale) do
      lines = @session.transcript.map { |speaker, text| "#{I18n.t("twilio_voice_calls.ai.speaker.#{speaker}")}: #{text}" }
      header = I18n.t('twilio_voice_calls.ai.note_title', agent: @setup.agent.name, outcome: I18n.t("twilio_voice_calls.ai.outcome.#{outcome_key}"))
      summary = @session.summary.present? ? ["#{I18n.t('twilio_voice_calls.ai.summary')}: #{@session.summary}"] : []
      [header, *summary, lines.join("\n")].join("\n\n").truncate(MAX_NOTE)
    end
  end

  def outcome_key
    @setup.message? ? "message_#{outcome}" : outcome
  end

  def hand_off
    return if @call.conversation.nil?

    Crm::AiAgents::Handoff.new(agent: @setup.agent, conversation: @call.conversation, reason: handoff_reason,
                               summary: @session.summary).perform
  end

  def handoff_reason
    reason = outcome == 'failed' ? 'ai_unavailable' : @session.reason
    HANDOFF_REASONS.fetch(reason, 'requested_by_ai')
  end
end
