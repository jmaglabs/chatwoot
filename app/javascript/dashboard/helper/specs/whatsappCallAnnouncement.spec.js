import {
  announcementLanguageName,
  callAnnouncement,
} from '../whatsappCallAnnouncement';

describe('callAnnouncement', () => {
  const build = overrides =>
    callAnnouncement({
      record: true,
      transcribe: false,
      purpose: 'treino',
      language: 'pt',
      ...overrides,
    });

  it('has one text for each choice', () => {
    expect(build()).toBe('Esta ligação será gravada para: treino');
    expect(build({ record: false, transcribe: true })).toBe(
      'Esta ligação será transcrita para: treino'
    );
    expect(build({ transcribe: true })).toBe(
      'Esta ligação será gravada e transcrita para: treino'
    );
    expect(build({ record: false })).toBe('');
  });

  it('uses the English text for its variants, but not for es_ES', () => {
    expect(build({ language: 'en_GB' })).toBe(
      'This call will be recorded for: treino'
    );
    expect(build({ language: 'es_ES' })).toContain('con este fin:');
    expect(build({ language: 'es' })).toContain('se grabará para:');
  });

  // Same list as WhatsappVoiceCallCaptureSettings::LANGUAGES.
  it.each(
    'pt en en_US en_AU en_CA en_GB en_IN en_NZ es es_ES fr de it nl hi kn te vi'.split(
      ' '
    )
  )('has a text for %s', language => {
    expect(build({ language, transcribe: true })).toMatch(/.+ treino$/);
  });
});

describe('announcementLanguageName', () => {
  it('names the languages in the language of the screen', () => {
    expect(announcementLanguageName('pt', 'pt_BR')).toBe('Português (Brasil)');
    expect(announcementLanguageName('fr', 'pt_BR')).toBe('Francês');
    expect(announcementLanguageName('fr', 'en')).toBe('French');
  });
});
