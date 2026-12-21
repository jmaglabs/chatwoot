import {
  aiVoiceFormErrors,
  aiVoiceFormFromInbox,
  aiVoiceSettingsParams,
} from './twilioVoiceAiForm';

describe('twilioVoiceAiForm', () => {
  it('starts off, with the default voice and limits, for an inbox without settings', () => {
    expect(aiVoiceFormFromInbox({})).toEqual({
      enabled: false,
      agent_id: null,
      voice: 'marin',
      greeting: '',
      max_minutes: 5,
      max_cost: 0.5,
      take_message: true,
    });
  });

  it('shows the saved settings in minutes and dollars and sends them back in seconds and cents', () => {
    const form = aiVoiceFormFromInbox({
      ai_voice_settings: {
        enabled: true,
        agent_id: 7,
        voice: 'cedar',
        greeting: 'Olá!',
        max_seconds: 600,
        max_cost_cents: 120,
        take_message: false,
      },
    });

    expect(form).toMatchObject({
      max_minutes: 10,
      max_cost: 1.2,
      take_message: false,
    });
    expect(aiVoiceSettingsParams({ ...form, greeting: '  Oi  ' })).toEqual({
      enabled: true,
      agent_id: 7,
      voice: 'cedar',
      greeting: 'Oi',
      max_seconds: 600,
      max_cost_cents: 120,
      take_message: false,
    });
  });

  it('falls back to the default voice when the saved one is unknown', () => {
    expect(
      aiVoiceFormFromInbox({ ai_voice_settings: { voice: 'robot' } }).voice
    ).toBe('marin');
  });

  it('flags limits out of range and a long greeting', () => {
    const valid = aiVoiceFormFromInbox({});
    expect(aiVoiceFormErrors(valid)).toEqual({});
    expect(
      aiVoiceFormErrors({
        ...valid,
        max_minutes: 16,
        max_cost: 0.01,
        greeting: 'a'.repeat(301),
      })
    ).toEqual({ max_minutes: true, max_cost: true, greeting: true });
    expect(aiVoiceFormErrors({ ...valid, max_minutes: 2.5 })).toEqual({
      max_minutes: true,
    });
  });
});
