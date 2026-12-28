import { flushPromises, mount } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import TwilioVoiceCallsAPI from 'dashboard/api/twilioVoiceCalls';
import { useAlert } from 'dashboard/composables';
import { downloadBlob } from 'dashboard/helper/downloadHelper';
import CallLogCaptures from '../components/CallLogCaptures.vue';

withFullI18n('pt_BR');
const isAdmin = vi.hoisted(() => ({ value: true }));
vi.mock('dashboard/composables/useAdmin', () => ({
  useAdmin: () => ({ isAdmin }),
}));
vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));
vi.mock('dashboard/helper/downloadHelper', () => ({ downloadBlob: vi.fn() }));
vi.mock('dashboard/api/twilioVoiceCalls', () => ({
  default: { downloadRecording: vi.fn() },
}));

const textOf = call =>
  mount(CallLogCaptures, {
    props: { call: { call_id: 1, source: 'whatsapp', ...call } },
  })
    .text()
    .replace(/\s+/g, ' ');

describe('CallLogCaptures', () => {
  describe('download', () => {
    const call = {
      call_id: 5,
      display_id: 12,
      source: 'twilio',
      created_at: Date.UTC(2026, 11, 28, 15) / 1000,
      recording: 'ready',
      recording_parts: 2,
      transcript: 'unsupported',
    };
    const render = props =>
      mount(CallLogCaptures, { props: { call, ...props } });
    const button = wrapper => wrapper.find('[data-testid="call-log-download"]');

    beforeEach(() => {
      vi.clearAllMocks();
      isAdmin.value = true;
      TwilioVoiceCallsAPI.downloadRecording.mockImplementation((id, part) =>
        Promise.resolve({ data: `part ${part}` })
      );
    });

    it('saves every part, also with the recording open', async () => {
      const wrapper = render({ isOpen: true });
      expect(wrapper.text()).toContain('Fechar');
      expect(button(wrapper).text()).toBe('Baixar gravação');
      expect(button(wrapper).attributes('aria-label')).toBe(
        'Baixar gravação da ligação #12'
      );

      await button(wrapper).trigger('click');
      await flushPromises();
      expect(downloadBlob.mock.calls).toEqual([
        ['ligacao-12-2026-12-28-parte-1.mp3', 'part 0'],
        ['ligacao-12-2026-12-28-parte-2.mp3', 'part 1'],
      ]);
      expect(wrapper.emitted('open')).toBeUndefined();
    });

    it('saves nothing and says so when a part fails', async () => {
      TwilioVoiceCallsAPI.downloadRecording.mockRejectedValueOnce(new Error());
      const wrapper = render();
      await button(wrapper).trigger('click');
      await flushPromises();
      expect(downloadBlob).not.toHaveBeenCalled();
      expect(useAlert).toHaveBeenCalledWith(
        'Não foi possível baixar a gravação. Tente de novo.'
      );
    });

    it('is not there without a recording or for who is not an administrator', () => {
      const pending = { ...call, recording: 'pending' };
      expect(button(render({ call: pending })).exists()).toBe(false);

      isAdmin.value = false;
      const wrapper = render();
      expect(wrapper.text()).toContain('Ouvir gravação');
      expect(button(wrapper).exists()).toBe(false);
    });
  });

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
