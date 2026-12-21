# Portions adapted from DeskVoice, Copyright (c) 2026 Rafael Melgaço e contribuidores, MIT License
# (see THIRD_PARTY_NOTICES.md).
#
# Estimated cost of a call answered by the AI (OpenAI Realtime), in US dollar cents, like
# Crm::Ai::Pricing. USD per 1M tokens, from developers.openai.com/api/docs/pricing (read 20/12/2026).
#
# The text price of the mini model was not on the page we read: it is charged at the audio price,
# which overestimates and never underestimates. The caller's speech is also transcribed
# (TRANSCRIBE_MODEL) for the note of the call, charged apart.
# Twilio bills the minutes and the Media Stream on its own invoice; that cost is not here.
module TwilioVoice::Ai::Pricing
  REALTIME = {
    'gpt-realtime-2.1-mini' => { audio_in: 10.0, audio_out: 20.0, text_in: 10.0, text_out: 20.0, cached: 0.30 },
    'gpt-realtime-2.1' => { audio_in: 32.0, audio_out: 64.0, text_in: 4.0, text_out: 24.0, cached: 0.40 }
  }.freeze
  TRANSCRIBE_MODEL = 'gpt-4o-mini-transcribe'.freeze
  # gpt-4o-mini-transcribe: USD 1.25 in and 5.00 out per 1M tokens, or about USD 0.003 per minute.
  TRANSCRIBE = { in: 1.25, out: 5.0, per_minute: 0.003 }.freeze
  TOKENS_PER_UNIT = 1_000_000

  module_function

  # usage: the `usage` of a Realtime `response.done`. Returns [input_tokens, output_tokens, cents].
  def response(model, usage) # rubocop:disable Metrics/AbcSize
    usage = usage.to_h
    price = REALTIME.fetch(model, REALTIME.values.max_by { |item| item[:audio_out] })
    input = usage['input_token_details'].to_h
    output = usage['output_token_details'].to_h
    usd = if input.empty? || output.empty?
            # Without the detail everything is new audio: an overestimate.
            (usage['input_tokens'].to_i * price[:audio_in]) + (usage['output_tokens'].to_i * price[:audio_out])
          else
            input_usd(input, price) + (output['audio_tokens'].to_i * price[:audio_out]) + (output['text_tokens'].to_i * price[:text_out])
          end
    [usage['input_tokens'].to_i, usage['output_tokens'].to_i, cents(usd / TOKENS_PER_UNIT)]
  end

  # Cached tokens are charged at the cached price, the rest at the audio or text price.
  def input_usd(input, price)
    cached = input['cached_tokens_details'].to_h
    ([input['audio_tokens'].to_i - cached['audio_tokens'].to_i, 0].max * price[:audio_in]) +
      ([input['text_tokens'].to_i - cached['text_tokens'].to_i, 0].max * price[:text_in]) +
      (input['cached_tokens'].to_i * price[:cached])
  end

  # usage: the `usage` of `conversation.item.input_audio_transcription.completed` (tokens or duration);
  # nil: `seconds` of audio sent since the last one.
  def transcription(usage, seconds)
    usage = usage.to_h
    usd = case usage['type']
          when 'tokens' then ((usage['input_tokens'].to_i * TRANSCRIBE[:in]) + (usage['output_tokens'].to_i * TRANSCRIBE[:out])) / TOKENS_PER_UNIT
          when 'duration' then usage['seconds'].to_f / 60 * TRANSCRIBE[:per_minute]
          else seconds.to_f / 60 * TRANSCRIBE[:per_minute]
          end
    cents(usd)
  end

  def cents(usd)
    (usd.to_d * 100).round(6)
  end
end
