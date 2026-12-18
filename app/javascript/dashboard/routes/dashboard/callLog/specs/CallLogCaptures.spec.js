import { mount } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import CallLogCaptures from '../components/CallLogCaptures.vue';

withFullI18n('pt_BR');

const textOf = call =>
  mount(CallLogCaptures, {
    props: { call: { call_id: 1, source: 'whatsapp', ...call } },
  })
    .text()
    .replace(/\s+/g, ' ');

describe('CallLogCaptures', () => {
  it.each([
    [
      'whatsapp',
      'off',
      'off',
      'Gravação e transcrição desligadas nesta caixa.',
    ],
    ['whatsapp', 'none', 'none', 'Sem gravação nem transcrição desta ligação.'],
    ['video', 'unsupported', 'unsupported', 'Chamada de vídeo não é gravada.'],
  ])('%s: one reason for both', (source, recording, transcript, text) => {
    expect(textOf({ source, recording, transcript })).toBe(text);
  });

  it('gives each one its own reason', () => {
    const phone = textOf({
      source: 'twilio',
      recording: 'off',
      transcript: 'unsupported',
    });
    expect(phone).toContain('Gravação desligada nesta caixa.');
    expect(phone).toContain('Ligação por telefone não tem transcrição.');

    const whatsapp = textOf({ recording: 'failed', transcript: 'none' });
    expect(whatsapp).toContain('Gravação indisponível.');
    expect(whatsapp).toContain('Sem transcrição desta ligação.');
  });

  it('every reason has a text in both languages', async () => {
    const [pt, en] = await Promise.all([
      import('dashboard/i18n/locale/pt_BR/callLog.json'),
      import('dashboard/i18n/locale/en/callLog.json'),
    ]);
    const keys = value =>
      typeof value === 'string'
        ? ''
        : Object.entries(value).map(([key, child]) => [key, keys(child)]);
    expect(keys(pt.default)).toEqual(keys(en.default));
  });
});
