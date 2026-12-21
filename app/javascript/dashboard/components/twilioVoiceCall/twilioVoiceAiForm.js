// "Atendimento por voz com IA" form of a "Ligação (Twilio)" inbox.
// Same lists and ranges the server keeps (TwilioVoice::Ai::Settings): minutes and US dollars here,
// seconds and cents there.
export const AI_VOICE_VOICES = [
  'marin',
  'cedar',
  'alloy',
  'ash',
  'ballad',
  'coral',
  'echo',
  'sage',
  'shimmer',
  'verse',
];

export const AI_VOICE_LIMITS = {
  greeting: 300,
  minMinutes: 1,
  maxMinutes: 15,
  minCost: 0.05,
  maxCost: 5,
};

const DEFAULTS = {
  enabled: false,
  agent_id: null,
  voice: AI_VOICE_VOICES[0],
  greeting: '',
  max_seconds: 300,
  max_cost_cents: 50,
  take_message: true,
};

export const aiVoiceFormFromInbox = inbox => {
  const settings = { ...DEFAULTS, ...(inbox?.ai_voice_settings || {}) };
  return {
    enabled: !!settings.enabled,
    agent_id: settings.agent_id ?? null,
    voice: AI_VOICE_VOICES.includes(settings.voice)
      ? settings.voice
      : DEFAULTS.voice,
    greeting: settings.greeting || '',
    max_minutes: Math.round(Number(settings.max_seconds) / 60),
    max_cost: Number(settings.max_cost_cents) / 100,
    take_message: settings.take_message !== false,
  };
};

const inRange = (value, min, max) =>
  Number.isFinite(value) && value >= min && value <= max;

export const aiVoiceFormErrors = form => {
  const errors = {};
  const minutes = Number(form.max_minutes);
  if (
    !Number.isInteger(minutes) ||
    !inRange(minutes, AI_VOICE_LIMITS.minMinutes, AI_VOICE_LIMITS.maxMinutes)
  ) {
    errors.max_minutes = true;
  }
  if (
    !inRange(
      Number(form.max_cost),
      AI_VOICE_LIMITS.minCost,
      AI_VOICE_LIMITS.maxCost
    )
  ) {
    errors.max_cost = true;
  }
  if (String(form.greeting || '').length > AI_VOICE_LIMITS.greeting) {
    errors.greeting = true;
  }
  return errors;
};

export const aiVoiceSettingsParams = form => ({
  enabled: !!form.enabled,
  agent_id: form.agent_id || null,
  voice: form.voice,
  greeting: String(form.greeting || '').trim(),
  max_seconds: Number(form.max_minutes) * 60,
  max_cost_cents: Math.round(Number(form.max_cost) * 100),
  take_message: !!form.take_message,
});
