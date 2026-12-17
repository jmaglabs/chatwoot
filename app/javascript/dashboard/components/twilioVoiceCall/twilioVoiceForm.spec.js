import {
  emptyTwilioVoiceForm,
  twilioVoiceChannelParams,
  twilioVoiceFormErrors,
  twilioVoiceFormFromInbox,
} from './twilioVoiceForm';

// Fictitious credentials in the right format; nothing here reaches Twilio.
const validForm = () => ({
  ...emptyTwilioVoiceForm(),
  phone_number: ' +5511333330000 ',
  account_sid: `AC${'a'.repeat(32)}`,
  auth_token: 'fake-auth-token',
  api_key_sid: `SK${'b'.repeat(32)}`,
  api_key_secret: 'fake-api-secret',
  twiml_app_sid: `AP${'c'.repeat(32)}`,
  ring_seconds: 30,
});

describe('twilioVoiceForm', () => {
  it('accepts a complete form', () => {
    expect(twilioVoiceFormErrors(validForm())).toEqual({});
  });

  it('flags each field in the wrong format', () => {
    const errors = twilioVoiceFormErrors({
      ...emptyTwilioVoiceForm(),
      phone_number: '11999990000',
      account_sid: 'SK123',
      api_key_sid: `AC${'b'.repeat(32)}`,
      twiml_app_sid: 'AP',
      ring_seconds: 5,
    });
    expect(Object.keys(errors).sort()).toEqual([
      'account_sid',
      'api_key_secret',
      'api_key_sid',
      'auth_token',
      'phone_number',
      'ring_seconds',
      'twiml_app_sid',
    ]);
  });

  it('only requires the secrets when creating', () => {
    const form = { ...validForm(), auth_token: '', api_key_secret: ' ' };
    expect(twilioVoiceFormErrors(form, { creating: false })).toEqual({});
    expect(Object.keys(twilioVoiceFormErrors(form))).toEqual([
      'auth_token',
      'api_key_secret',
    ]);
  });

  it('sends trimmed values and leaves blank secrets out on update', () => {
    const form = { ...validForm(), api_key_secret: '' };
    const params = twilioVoiceChannelParams(form, { creating: false });
    expect(params.phone_number).toBe('+5511333330000');
    expect(params.auth_token).toBe('fake-auth-token');
    expect(params).not.toHaveProperty('api_key_secret');
    expect(params.ring_seconds).toBe(30);
  });

  it('fills the settings form from the inbox without any secret', () => {
    const form = twilioVoiceFormFromInbox({
      phone_number: '+5511333330000',
      account_sid: 'AC1',
      api_key_sid: 'SK1',
      twiml_app_sid: 'AP1',
      ring_seconds: 40,
      twilio_voice_recording_enabled: true,
    });
    expect(form).toMatchObject({
      phone_number: '+5511333330000',
      ring_seconds: 40,
      recording_enabled: true,
      auth_token: '',
      api_key_secret: '',
    });
  });
});
