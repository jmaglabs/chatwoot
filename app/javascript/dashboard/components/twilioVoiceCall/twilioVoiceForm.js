// Fields of a "Ligação (Twilio)" inbox, shared by the create page and the settings tab.
// Same formats the server validates (Channel::TwilioVoice).
export const TWILIO_VOICE_FORMATS = {
  phone_number: /^\+[1-9]\d{7,14}$/,
  account_sid: /^AC[0-9a-f]{32}$/i,
  api_key_sid: /^SK[0-9a-f]{32}$/i,
  twiml_app_sid: /^AP[0-9a-f]{32}$/i,
};

export const TWILIO_VOICE_SECRETS = ['auth_token', 'api_key_secret'];
export const RING_SECONDS_MIN = 10;
export const RING_SECONDS_MAX = 60;
export const RING_SECONDS_DEFAULT = 25;

export const emptyTwilioVoiceForm = () => ({
  phone_number: '',
  account_sid: '',
  auth_token: '',
  api_key_sid: '',
  api_key_secret: '',
  twiml_app_sid: '',
  recording_enabled: false,
  ring_seconds: RING_SECONDS_DEFAULT,
});

export const twilioVoiceFormFromInbox = inbox => ({
  ...emptyTwilioVoiceForm(),
  phone_number: inbox?.phone_number || '',
  account_sid: inbox?.account_sid || '',
  api_key_sid: inbox?.api_key_sid || '',
  twiml_app_sid: inbox?.twiml_app_sid || '',
  recording_enabled: !!inbox?.twilio_voice_recording_enabled,
  ring_seconds: inbox?.ring_seconds || RING_SECONDS_DEFAULT,
});

const trimmed = value => String(value ?? '').trim();

// Field keys with a problem. Secrets are only required when creating: on an
// existing inbox a blank secret keeps the stored one.
export const twilioVoiceFormErrors = (form, { creating = true } = {}) => {
  const errors = {};
  Object.entries(TWILIO_VOICE_FORMATS).forEach(([key, format]) => {
    if (!format.test(trimmed(form[key]))) errors[key] = true;
  });
  if (creating) {
    TWILIO_VOICE_SECRETS.forEach(key => {
      if (!trimmed(form[key])) errors[key] = true;
    });
  }
  const ring = Number(form.ring_seconds);
  if (
    !Number.isInteger(ring) ||
    ring < RING_SECONDS_MIN ||
    ring > RING_SECONDS_MAX
  ) {
    errors.ring_seconds = true;
  }
  return errors;
};

// Channel params sent to the inboxes API. Blank secrets are left out on update.
export const twilioVoiceChannelParams = (form, { creating = true } = {}) => {
  const params = {
    phone_number: trimmed(form.phone_number),
    account_sid: trimmed(form.account_sid),
    api_key_sid: trimmed(form.api_key_sid),
    twiml_app_sid: trimmed(form.twiml_app_sid),
    recording_enabled: !!form.recording_enabled,
    ring_seconds: Number(form.ring_seconds),
  };
  TWILIO_VOICE_SECRETS.forEach(key => {
    const value = trimmed(form[key]);
    if (creating || value) params[key] = value;
  });
  return params;
};
