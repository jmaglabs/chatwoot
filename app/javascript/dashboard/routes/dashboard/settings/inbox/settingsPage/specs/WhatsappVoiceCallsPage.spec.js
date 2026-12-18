import { ref } from 'vue';
import { mount, flushPromises } from '@vue/test-utils';
import { createI18n } from 'vue-i18n';
import WhatsappVoiceCallsPage from '../WhatsappVoiceCallsPage.vue';
import WhatsappVoiceCallsAPI from 'dashboard/api/whatsappVoiceCalls';
import ptBR from 'dashboard/i18n/locale/pt_BR/whatsappVoiceCall.json';
import en from 'dashboard/i18n/locale/en/whatsappVoiceCall.json';

const { alert, dispatch, isAdmin, offModules, openDialog, closeDialog } =
  vi.hoisted(() => ({
    alert: vi.fn(),
    dispatch: vi.fn(() => Promise.resolve()),
    isAdmin: { value: true },
    offModules: { value: [] },
    openDialog: vi.fn(),
    closeDialog: vi.fn(),
  }));

vi.mock('dashboard/composables', () => ({ useAlert: alert }));
vi.mock('dashboard/composables/useAdmin', () => ({
  useAdmin: () => ({ isAdmin: ref(isAdmin.value) }),
}));
vi.mock('dashboard/composables/useAccountModules', () => ({
  useAccountModules: () => ({
    isModuleOn: flag => !offModules.value.includes(flag),
  }),
}));
vi.mock('vuex', () => ({
  useStore: () => ({ dispatch }),
}));
vi.mock('dashboard/api/whatsappVoiceCalls', () => ({
  default: {
    getSettings: vi.fn(),
    updateSettings: vi.fn(),
    getMetaStatus: vi.fn(),
    setMetaCalling: vi.fn(),
    turnMetaSipOff: vi.fn(),
  },
}));

const settings = (overrides = {}) => ({
  enabled: true,
  outbound_enabled: false,
  embedded_signup: false,
  phone_number: '+5511900000000',
  webhook_url: 'https://chat.example.com/webhooks/whatsapp',
  last_calls_event_at: null,
  ...overrides,
});
const EVENT = { last_calls_event_at: '2026-12-17T18:00:00Z' };

const DialogStub = {
  name: 'Dialog',
  props: ['title', 'description', 'confirmButtonLabel', 'type', 'isLoading'],
  emits: ['confirm'],
  template: '<div data-test-id="confirm-dialog">{{ title }}</div>',
  methods: { open: openDialog, close: closeDialog },
};

const given = (inbox, status, error = null, sip = undefined) => {
  WhatsappVoiceCallsAPI.getSettings.mockResolvedValue({
    data: settings(inbox),
  });
  WhatsappVoiceCallsAPI.getMetaStatus.mockResolvedValue({
    data: { status, error, sip },
  });
};
const SIP_ON = { enabled: true, servers: ['sip.example.com'] };
const SIP_OFF = { enabled: false, servers: ['sip.example.com'] };

const render = (locale = 'pt_BR') =>
  mount(WhatsappVoiceCallsPage, {
    props: { inbox: { id: 6 } },
    attachTo: document.body,
    global: {
      plugins: [
        createI18n({
          legacy: false,
          locale,
          messages: { pt_BR: ptBR, en },
        }),
      ],
      stubs: { Spinner: true, Dialog: DialogStub },
    },
  });

let wrapper;
const mountPage = async locale => {
  wrapper = render(locale);
  await flushPromises();
};

const byTestId = id => wrapper.find(`[data-test-id="${id}"]`);
const step = key => byTestId(`whatsapp-calls-step-${key}`);
const stepStatus = key =>
  step(key).find('[data-test-id="setup-step-status"]').text();
const header = key => step(key).find('[data-test-id="setup-step-header"]');
const openSteps = () =>
  ['number', 'receive', 'events', 'outbound'].filter(
    key => header(key).attributes('aria-expanded') === 'true'
  );
const summary = () => byTestId('whatsapp-calls-summary').text();
const confirmDialog = async () => {
  wrapper.findComponent(DialogStub).vm.$emit('confirm');
  await flushPromises();
};

describe('WhatsappVoiceCallsPage', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    isAdmin.value = true;
    offModules.value = [];
    given({}, 'ENABLED');
  });

  afterEach(() => wrapper?.unmount());

  describe('order of the steps', () => {
    it('asks for the number first and locks what depends on it', async () => {
      given({ enabled: false }, 'DISABLED');
      await mountPage();

      expect(summary()).toContain('0 de 3 passos prontos');
      expect(summary()).toContain('ativar as ligações no número');
      expect(openSteps()).toEqual(['number']);
      expect(stepStatus('number')).toBe('Faça agora');
      expect(stepStatus('receive')).toBe('Bloqueado: termine o passo 1');
      expect(stepStatus('events')).toBe('A seguir');
      expect(stepStatus('outbound')).toBe('Bloqueado: termine o passo 1');
      // A locked step shows only the title and the reason.
      expect(header('receive').element.tagName).toBe('DIV');
      expect(
        step('receive').find('[data-test-id="setup-step-content"]').exists()
      ).toBe(false);
      expect(byTestId('whatsapp-calls-switch').exists()).toBe(false);
      expect(byTestId('whatsapp-outbound-calls-switch').exists()).toBe(false);
    });

    it('points to "Receber ligações" when the number is already on at Meta', async () => {
      given({ enabled: false }, 'ENABLED');
      WhatsappVoiceCallsAPI.updateSettings.mockResolvedValue({
        data: settings(),
      });
      await mountPage();

      expect(summary()).toContain('1 de 3 passos prontos');
      expect(summary()).toContain('ligar "Receber ligações"');
      expect(openSteps()).toEqual(['receive']);
      expect(stepStatus('number')).toBe('Pronto');
      expect(stepStatus('outbound')).toBe('Bloqueado: termine o passo 2');

      byTestId('whatsapp-calls-turn-on').element.focus();
      await byTestId('whatsapp-calls-turn-on').trigger('click');
      await flushPromises();

      expect(WhatsappVoiceCallsAPI.updateSettings).toHaveBeenCalledWith(6, {
        enabled: true,
      });
      expect(stepStatus('receive')).toBe('Pronto');
      expect(openSteps()).toEqual(['events']);
      expect(stepStatus('outbound')).toContain('Opcional');
      // The clicked button left the page: the next step is read out.
      expect(document.activeElement).toBe(
        byTestId('whatsapp-calls-summary').element
      );
    });

    it('waits for the first call without locking "Fazer ligações"', async () => {
      await mountPage();

      expect(summary()).toContain('2 de 3 passos prontos');
      expect(byTestId('whatsapp-calls-last-event').text()).toContain(
        'Aguardando a primeira ligação'
      );
      expect(step('events').text()).toContain('"calls"');
      expect(byTestId('whatsapp-outbound-calls-switch').exists()).toBe(true);

      await byTestId('whatsapp-calls-open-configuration').trigger('click');
      expect(wrapper.emitted('goToConfiguration')).toHaveLength(1);

      given(EVENT, 'ENABLED');
      await byTestId('whatsapp-calls-events-recheck').trigger('click');
      await flushPromises();
      expect(summary()).toContain('Ligações funcionando');
    });

    it('shows an inbox that is all set as working, with the switches at hand', async () => {
      given({ ...EVENT, outbound_enabled: true }, 'ENABLED');
      await mountPage();

      expect(summary()).toContain('Ligações funcionando');
      expect(summary()).toContain('Os agentes também podem ligar');
      expect(openSteps()).toEqual([]);
      ['number', 'receive', 'events', 'outbound'].forEach(key =>
        expect(stepStatus(key)).toBe('Pronto')
      );
      expect(byTestId('whatsapp-calls-switch').attributes('aria-checked')).toBe(
        'true'
      );
      expect(
        byTestId('whatsapp-outbound-calls-switch').attributes('aria-checked')
      ).toBe('true');
      // No webhook instructions for who already did it.
      expect(byTestId('whatsapp-calls-manual-events').exists()).toBe(false);
      expect(WhatsappVoiceCallsAPI.updateSettings).not.toHaveBeenCalled();
      expect(WhatsappVoiceCallsAPI.setMetaCalling).not.toHaveBeenCalled();
    });

    it('subscribes by itself on embedded signup inboxes', async () => {
      given({ embedded_signup: true }, 'ENABLED');
      await mountPage();

      expect(stepStatus('events')).toBe('Pronto');
      expect(step('events').text()).toContain('Automático nesta caixa');
      expect(byTestId('whatsapp-calls-open-configuration').exists()).toBe(
        false
      );
      expect(summary()).toContain('Ligações funcionando');
    });

    it('opens and closes a step by keyboard-friendly buttons', async () => {
      await mountPage();
      const button = header('number');

      expect(button.element.tagName).toBe('BUTTON');
      expect(button.attributes('aria-expanded')).toBe('false');
      const content = wrapper.find(`#${button.attributes('aria-controls')}`);
      expect(content.isVisible()).toBe(false);
      await button.trigger('click');
      expect(button.attributes('aria-expanded')).toBe('true');
      expect(content.isVisible()).toBe(true);
      const switchButton = byTestId('whatsapp-calls-switch');
      expect(
        wrapper.find(`#${switchButton.attributes('aria-labelledby')}`).text()
      ).toContain('Receber ligações');
    });
  });

  describe('dependency on the way back', () => {
    it('asks before turning off "Receber" when "Fazer" goes off with it', async () => {
      given({ ...EVENT, outbound_enabled: true }, 'ENABLED');
      WhatsappVoiceCallsAPI.updateSettings.mockResolvedValue({
        data: settings({ ...EVENT, enabled: false }),
      });
      await mountPage();

      await byTestId('whatsapp-calls-switch').trigger('click');
      expect(openDialog).toHaveBeenCalled();
      expect(WhatsappVoiceCallsAPI.updateSettings).not.toHaveBeenCalled();
      expect(wrapper.findComponent(DialogStub).props('description')).toContain(
        'desligam junto'
      );

      await confirmDialog();
      expect(WhatsappVoiceCallsAPI.updateSettings).toHaveBeenCalledWith(6, {
        enabled: false,
      });
      expect(closeDialog).toHaveBeenCalled();
      expect(stepStatus('receive')).toBe('Faça agora');
      expect(stepStatus('outbound')).toBe('Bloqueado: termine o passo 2');
    });

    it('reloads only this inbox after saving, so the tab stays on screen with the focus', async () => {
      given(EVENT, 'ENABLED');
      WhatsappVoiceCallsAPI.updateSettings.mockResolvedValue({
        data: settings({ ...EVENT, outbound_enabled: true }),
      });
      await mountPage();
      await header('number').trigger('click');
      const outbound = byTestId('whatsapp-outbound-calls-switch');
      outbound.element.focus();
      await outbound.trigger('click');
      await flushPromises();

      expect(dispatch.mock.calls).toEqual([['inboxes/getItem', 6]]);
      expect(document.activeElement).toBe(outbound.element);
      expect(openSteps()).toEqual(['number']);
      expect(WhatsappVoiceCallsAPI.getMetaStatus).toHaveBeenCalledTimes(1);
    });

    it('says a payment method is needed even to only receive', async () => {
      await mountPage();
      await header('receive').trigger('click');
      expect(byTestId('whatsapp-calls-payment').text()).toContain(
        'forma de pagamento válida'
      );
      expect(wrapper.text()).toContain(
        ptBR.WHATSAPP_VOICE_CALL.SETTINGS.COSTS.RECEIVED
      );
    });

    it('turns off "Receber" at once when "Fazer" is off', async () => {
      given(EVENT, 'ENABLED');
      WhatsappVoiceCallsAPI.updateSettings.mockResolvedValue({
        data: settings({ ...EVENT, enabled: false }),
      });
      await mountPage();
      await byTestId('whatsapp-calls-switch').trigger('click');
      await flushPromises();

      expect(openDialog).not.toHaveBeenCalled();
      expect(WhatsappVoiceCallsAPI.updateSettings).toHaveBeenCalledTimes(1);
    });

    it('shows the next steps with a problem when the number is turned off at Meta', async () => {
      given({ ...EVENT, outbound_enabled: true }, 'ENABLED');
      WhatsappVoiceCallsAPI.setMetaCalling.mockResolvedValue({
        data: { status: 'DISABLED', error: null },
      });
      await mountPage();
      await header('number').trigger('click');
      await byTestId('whatsapp-calls-meta-disable').trigger('click');
      expect(WhatsappVoiceCallsAPI.setMetaCalling).not.toHaveBeenCalled();
      await confirmDialog();

      expect(WhatsappVoiceCallsAPI.setMetaCalling).toHaveBeenCalledWith(
        6,
        false
      );
      expect(summary()).toContain('desativado na Meta');
      expect(stepStatus('number')).toBe('Faça agora');
      expect(stepStatus('receive')).toBe('Com problema');
      expect(stepStatus('outbound')).toBe('Com problema');
      expect(openSteps()).toEqual(['number']);
    });

    it('keeps the switch as it was when saving fails', async () => {
      given(EVENT, 'ENABLED');
      WhatsappVoiceCallsAPI.updateSettings.mockRejectedValue(new Error('500'));
      await mountPage();
      await byTestId('whatsapp-outbound-calls-switch').trigger('click');
      await flushPromises();

      expect(
        byTestId('whatsapp-outbound-calls-switch').attributes('aria-checked')
      ).toBe('false');
      expect(alert).toHaveBeenCalledWith(
        'Não foi possível salvar as configurações de ligação'
      );
    });

    it('locks "Fazer ligações" while the account resource is off', async () => {
      offModules.value = ['whatsapp_outbound_calls'];
      given({ ...EVENT, outbound_enabled: true }, 'ENABLED');
      await mountPage();

      expect(stepStatus('outbound')).toContain('recurso desligado nesta conta');
      expect(byTestId('whatsapp-outbound-calls-switch').exists()).toBe(false);
      expect(summary()).toContain('Ligações funcionando');
      expect(summary()).not.toContain('passo 4');
    });
  });

  describe('number at Meta', () => {
    it('turns calling on after confirmation and moves to the next step', async () => {
      given({ enabled: false }, 'DISABLED');
      WhatsappVoiceCallsAPI.setMetaCalling.mockResolvedValue({
        data: { status: 'ENABLED', error: null },
      });
      await mountPage();

      expect(byTestId('whatsapp-calls-meta-requirement').text()).toContain(
        '2.000'
      );
      await byTestId('whatsapp-calls-meta-enable').trigger('click');
      expect(openDialog).toHaveBeenCalled();
      expect(WhatsappVoiceCallsAPI.setMetaCalling).not.toHaveBeenCalled();
      await confirmDialog();

      expect(WhatsappVoiceCallsAPI.setMetaCalling).toHaveBeenCalledWith(
        6,
        true
      );
      expect(alert).toHaveBeenCalledWith('Ligações ativadas no número');
      expect(openSteps()).toEqual(['receive']);
      expect(document.activeElement).toBe(
        byTestId('whatsapp-calls-summary').element
      );
    });

    it.each([
      ['138015', '2.000 clientes por dia', false],
      ['138018', 'assinar o campo "calls"', true],
      ['190', 'A conexão com a Meta expirou', true],
      ['100', 'Resposta da Meta: Bad number', false],
    ])(
      'explains on the step itself why Meta refused (%s)',
      async (code, text, configuration) => {
        given({ enabled: false }, 'DISABLED');
        WhatsappVoiceCallsAPI.setMetaCalling.mockRejectedValue({
          response: {
            data: { status: 'ERROR', error: { code, message: 'Bad number' } },
          },
        });
        await mountPage();
        await byTestId('whatsapp-calls-meta-enable').trigger('click');
        await confirmDialog();

        expect(
          step('number')
            .find('[data-test-id="whatsapp-calls-meta-error"]')
            .text()
        ).toContain(text);
        expect(byTestId('whatsapp-calls-meta-configuration').exists()).toBe(
          configuration
        );
        // Still off, so the user can try again.
        expect(byTestId('whatsapp-calls-meta-enable').exists()).toBe(true);
        expect(openSteps()).toEqual(
          code === '138018' ? ['number', 'events'] : ['number']
        );
      }
    );

    it('says it could not confirm at Meta and keeps what is on', async () => {
      given({ ...EVENT, outbound_enabled: true }, 'ERROR', {
        code: '190',
        message: 'Session has expired',
      });
      await mountPage();

      expect(summary()).toContain('Não deu para confirmar o número na Meta');
      expect(stepStatus('number')).toBe('Com problema');
      expect(stepStatus('receive')).toBe('Pronto');
      expect(byTestId('whatsapp-calls-meta-enable').exists()).toBe(false);
      await byTestId('whatsapp-calls-meta-configuration').trigger('click');
      expect(wrapper.emitted('goToConfiguration')).toHaveLength(1);
    });

    it('lets the user turn it on when Meta does not send the status', async () => {
      given({ enabled: false }, 'UNKNOWN');
      await mountPage();

      expect(byTestId('whatsapp-calls-meta-error').text()).toContain(
        'A Meta não informou'
      );
      expect(byTestId('whatsapp-calls-meta-enable').exists()).toBe(true);
    });

    it('checks the status again', async () => {
      await mountPage();
      given({}, 'DISABLED');
      await byTestId('whatsapp-calls-meta-recheck').trigger('click');
      await flushPromises();

      expect(WhatsappVoiceCallsAPI.getMetaStatus).toHaveBeenCalledTimes(2);
      expect(byTestId('whatsapp-calls-meta-status').text()).toContain(
        'desativadas na Meta'
      );
    });
  });

  describe('number still tied to another calling system (SIP)', () => {
    it('warns on the number step and locks the next ones, even with Calling on', async () => {
      given({ ...EVENT, enabled: false }, 'ENABLED', null, SIP_ON);
      await mountPage();

      expect(summary()).toContain('ainda está ligado a outro sistema');
      expect(summary()).toContain('0 de 3 passos prontos');
      expect(openSteps()).toEqual(['number']);
      expect(stepStatus('number')).toBe('Com problema');
      ['receive', 'events', 'outbound'].forEach(key =>
        expect(stepStatus(key)).toBe('Bloqueado: termine o passo 1')
      );
      expect(byTestId('whatsapp-calls-sip-notice').text()).toContain(
        'servidor sip.example.com'
      );
      expect(byTestId('whatsapp-calls-meta-status').exists()).toBe(false);
      expect(byTestId('whatsapp-calls-meta-enable').exists()).toBe(false);
      expect(byTestId('whatsapp-calls-meta-disable').exists()).toBe(false);
    });

    it('also warns an inbox that was working, and lets it be turned off', async () => {
      given({ ...EVENT, outbound_enabled: true }, 'ENABLED', null, {
        enabled: true,
        servers: [],
      });
      await mountPage();

      expect(byTestId('whatsapp-calls-sip-notice').text()).toBe(
        ptBR.WHATSAPP_VOICE_CALL.SETTINGS.SIP.NOTICE
      );
      expect(stepStatus('receive')).toBe('Com problema');
      expect(byTestId('whatsapp-calls-needs-meta').text()).toContain(
        'ligado a outro sistema'
      );
      expect(byTestId('whatsapp-outbound-calls-warning').text()).toContain(
        'ligado a outro sistema'
      );
      expect(byTestId('whatsapp-calls-switch').element.disabled).toBe(false);
    });

    it('shows no conflict when only the stored servers are left', async () => {
      given(EVENT, 'ENABLED', null, SIP_OFF);
      await mountPage();

      expect(byTestId('whatsapp-calls-sip-notice').exists()).toBe(false);
      expect(summary()).toContain('Ligações funcionando');
    });

    it('turns it off after confirmation and goes on to the next step', async () => {
      given({ enabled: false }, 'ENABLED', null, SIP_ON);
      WhatsappVoiceCallsAPI.turnMetaSipOff.mockResolvedValue({
        data: { status: 'DISABLED', error: null, sip: SIP_OFF },
      });
      await mountPage();
      await byTestId('whatsapp-calls-sip-off').trigger('click');

      expect(openDialog).toHaveBeenCalled();
      expect(WhatsappVoiceCallsAPI.turnMetaSipOff).not.toHaveBeenCalled();
      expect(wrapper.findComponent(DialogStub).props('description')).toContain(
        'param de chegar no outro sistema'
      );
      await confirmDialog();

      expect(WhatsappVoiceCallsAPI.turnMetaSipOff).toHaveBeenCalledWith(6);
      expect(alert).toHaveBeenCalledWith('Número desligado do sistema antigo');
      expect(byTestId('whatsapp-calls-sip-notice').exists()).toBe(false);
      // Calling came off: the same step now asks to turn it on.
      expect(stepStatus('number')).toBe('Faça agora');
      expect(byTestId('whatsapp-calls-meta-enable').exists()).toBe(true);
    });

    it.each([
      ['sip_still_active', 'ainda mostra o número ligado ao outro sistema'],
      ['sip_unconfirmed', 'não deu para confirmar'],
      ['190', 'A conexão com a Meta expirou'],
    ])('keeps the notice when it did not work (%s)', async (code, text) => {
      given({ enabled: false }, 'ENABLED', null, SIP_ON);
      WhatsappVoiceCallsAPI.turnMetaSipOff.mockRejectedValue({
        response: { data: { status: 'ERROR', error: { code } } },
      });
      await mountPage();
      await byTestId('whatsapp-calls-sip-off').trigger('click');
      await confirmDialog();

      expect(byTestId('whatsapp-calls-meta-error').text()).toContain(text);
      expect(byTestId('whatsapp-calls-sip-notice').exists()).toBe(true);
      expect(alert).not.toHaveBeenCalledWith(
        'Número desligado do sistema antigo'
      );
    });

    it('shows the notice when the server refuses because SIP came back', async () => {
      given({ enabled: false }, 'ENABLED');
      const refused = { response: { data: { error: 'sip_active' } } };
      WhatsappVoiceCallsAPI.updateSettings.mockRejectedValue(refused);
      await mountPage();
      given({ enabled: false }, 'ENABLED', null, SIP_ON);
      await byTestId('whatsapp-calls-turn-on').trigger('click');
      await flushPromises();

      expect(byTestId('whatsapp-calls-sip-notice').exists()).toBe(true);
      expect(alert).toHaveBeenCalledWith(
        ptBR.WHATSAPP_VOICE_CALL.SETTINGS.SIP.REFUSED
      );
      wrapper.unmount();

      given({ enabled: false }, 'DISABLED');
      WhatsappVoiceCallsAPI.setMetaCalling.mockRejectedValue(refused);
      await mountPage();
      given({ enabled: false }, 'ENABLED', null, SIP_ON);
      await byTestId('whatsapp-calls-meta-enable').trigger('click');
      await confirmDialog();
      expect(byTestId('whatsapp-calls-sip-notice').exists()).toBe(true);
      expect(byTestId('whatsapp-calls-meta-error').exists()).toBe(false);
    });

    it('has no button for who is not an administrator', async () => {
      isAdmin.value = false;
      given({ enabled: false }, 'ENABLED', null, SIP_ON);
      await mountPage();

      expect(byTestId('whatsapp-calls-sip-off').exists()).toBe(false);
      expect(byTestId('whatsapp-calls-sip-help').text()).toContain(
        'Peça a um administrador'
      );
    });
  });

  it('shows no step until the inbox and Meta answered', async () => {
    let answer;
    WhatsappVoiceCallsAPI.getMetaStatus.mockReturnValue(
      new Promise(resolve => {
        answer = resolve;
      })
    );
    await mountPage();
    expect(byTestId('whatsapp-calls-loading').exists()).toBe(true);
    expect(byTestId('whatsapp-calls-summary').exists()).toBe(false);

    answer({ data: { status: 'ENABLED', error: null } });
    await flushPromises();
    expect(byTestId('whatsapp-calls-loading').exists()).toBe(false);
    expect(byTestId('whatsapp-calls-summary').exists()).toBe(true);
  });

  it('offers to try again when the settings do not load', async () => {
    WhatsappVoiceCallsAPI.getSettings.mockRejectedValueOnce(new Error('500'));
    await mountPage();
    expect(byTestId('whatsapp-calls-load-error').exists()).toBe(true);
    expect(byTestId('whatsapp-calls-summary').exists()).toBe(false);

    await byTestId('whatsapp-calls-load-retry').trigger('click');
    await flushPromises();
    expect(byTestId('whatsapp-calls-summary').exists()).toBe(true);
  });

  it('lets who is not an administrator see but not change', async () => {
    isAdmin.value = false;
    given({ enabled: true }, 'DISABLED');
    await mountPage();

    expect(byTestId('whatsapp-calls-admin-only').exists()).toBe(true);
    expect(byTestId('whatsapp-calls-meta-enable').exists()).toBe(false);
    expect(byTestId('whatsapp-calls-switch').element.disabled).toBe(true);
  });

  it('keeps all costs and limits, closed by default', async () => {
    await mountPage();
    const costs = byTestId('whatsapp-calls-costs');

    expect(costs.element.open).toBe(false);
    ['R$ 0,0556', 'gratuitas', '7 dias', '2 por semana', '100', '4 '].forEach(
      text => expect(costs.text()).toContain(text)
    );
    expect(wrapper.text()).not.toContain('/webhooks/whatsapp');
  });

  it('formats the last event date and works in English', async () => {
    given(EVENT, 'ENABLED');
    await mountPage();
    expect(byTestId('whatsapp-calls-last-event').text()).toContain(
      '17/12/2026'
    );
    wrapper.unmount();
    await mountPage('en');
    expect(summary()).toContain('Calls are working');
    expect(stepStatus('receive')).toBe('Ready');
  });

  describe('recording and transcription', () => {
    const LANGUAGES = ['pt', 'en_US', 'es'];
    const OFF = {
      record: false,
      transcribe: false,
      purpose: '',
      language: 'pt',
    };
    const ON = { ...OFF, record: true, purpose: 'melhorar o atendimento' };
    const captureInbox = (capture, overrides = {}) => ({
      ...EVENT,
      capture,
      capture_languages: LANGUAGES,
      ...overrides,
    });
    const openCapture = async (capture, overrides) => {
      given(captureInbox(capture, overrides), 'ENABLED');
      await mountPage();
      await header('capture').trigger('click');
    };
    const purposeField = () =>
      step('capture').find('[data-test-id="whatsapp-calls-capture"] textarea');
    const announcement = () =>
      byTestId('whatsapp-calls-capture-announcement').text();
    const submit = async () => {
      await byTestId('whatsapp-calls-capture').trigger('submit');
      await flushPromises();
    };

    it('is optional and starts with both off', async () => {
      await openCapture(OFF);

      expect(summary()).toContain('Ligações funcionando');
      expect(stepStatus('capture')).toBe('Opcional');
      expect(
        byTestId('whatsapp-calls-capture-record').attributes('aria-checked')
      ).toBe('false');
      expect(
        byTestId('whatsapp-calls-capture-transcribe').attributes('aria-checked')
      ).toBe('false');
      expect(purposeField().exists()).toBe(false);
      expect(byTestId('whatsapp-calls-capture-save').exists()).toBe(false);
    });

    it('asks for the purpose before saving', async () => {
      await openCapture(OFF);
      await byTestId('whatsapp-calls-capture-record').trigger('click');
      expect(byTestId('whatsapp-calls-capture-unsaved').exists()).toBe(true);
      expect(purposeField().attributes('maxlength')).toBe('250');

      await submit();
      expect(byTestId('whatsapp-calls-capture-error').text()).toContain(
        'Escreva o motivo'
      );
      expect(WhatsappVoiceCallsAPI.updateSettings).not.toHaveBeenCalled();
    });

    it('saves both with one purpose and one language and shows the announcement', async () => {
      await openCapture(OFF);
      await byTestId('whatsapp-calls-capture-record').trigger('click');
      expect(announcement()).toContain('Esta ligação será gravada para: …');
      await byTestId('whatsapp-calls-capture-transcribe').trigger('click');
      await purposeField().setValue('  melhorar o atendimento ');
      expect(announcement()).toContain(
        'Esta ligação será gravada e transcrita para: melhorar o atendimento'
      );
      await byTestId('whatsapp-calls-capture-language')
        .find('select')
        .setValue('en_US');
      expect(announcement()).toContain(
        'This call will be recorded and transcribed for:'
      );

      const saved = {
        record: true,
        transcribe: true,
        purpose: 'melhorar o atendimento',
        language: 'en_US',
      };
      WhatsappVoiceCallsAPI.updateSettings.mockResolvedValue({
        data: settings(captureInbox(saved)),
      });
      await submit();

      expect(WhatsappVoiceCallsAPI.updateSettings).toHaveBeenCalledWith(6, {
        capture: saved,
      });
      expect(stepStatus('capture')).toBe('Gravando e transcrevendo');
      expect(byTestId('whatsapp-calls-capture-unsaved').exists()).toBe(false);
    });

    it('turns off without asking for anything', async () => {
      await openCapture(ON);
      expect(stepStatus('capture')).toBe('Gravando');
      await byTestId('whatsapp-calls-capture-record').trigger('click');
      WhatsappVoiceCallsAPI.updateSettings.mockResolvedValue({
        data: settings(captureInbox({ ...ON, record: false })),
      });
      await submit();

      expect(
        WhatsappVoiceCallsAPI.updateSettings.mock.calls[0][1].capture
      ).toMatchObject({ record: false, transcribe: false });
      expect(alert).toHaveBeenCalledWith('Gravação e transcrição desligadas');
      expect(stepStatus('capture')).toBe('Opcional');
    });

    it('keeps what was typed when another step is saved or the save fails', async () => {
      await openCapture(OFF);
      await byTestId('whatsapp-calls-capture-record').trigger('click');
      await purposeField().setValue('auditoria');
      WhatsappVoiceCallsAPI.updateSettings.mockResolvedValueOnce({
        data: settings(captureInbox(OFF, { outbound_enabled: true })),
      });
      await byTestId('whatsapp-outbound-calls-switch').trigger('click');
      await flushPromises();
      expect(purposeField().element.value).toBe('auditoria');

      WhatsappVoiceCallsAPI.updateSettings.mockRejectedValueOnce(new Error());
      await submit();
      expect(purposeField().element.value).toBe('auditoria');
      expect(stepStatus('capture')).toBe('Opcional');
    });

    it('does not count extra spaces in the purpose as a change', async () => {
      await openCapture(ON);
      await purposeField().setValue(' melhorar  o atendimento ');
      expect(byTestId('whatsapp-calls-capture-unsaved').exists()).toBe(false);
      await purposeField().setValue('melhorar a venda');
      expect(byTestId('whatsapp-calls-capture-unsaved').exists()).toBe(true);
    });

    it('moves the focus to the step after saving', async () => {
      await openCapture(ON);
      await purposeField().setValue('auditoria');
      WhatsappVoiceCallsAPI.updateSettings.mockResolvedValue({
        data: settings(captureInbox({ ...ON, purpose: 'auditoria' })),
      });
      byTestId('whatsapp-calls-capture-save').element.focus();
      await submit();
      expect(document.activeElement).toBe(header('capture').element);
    });

    it('asks before "Receber ligações" turns them off too', async () => {
      await openCapture(ON);
      await byTestId('whatsapp-calls-switch').trigger('click');
      expect(openDialog).toHaveBeenCalled();
      expect(WhatsappVoiceCallsAPI.updateSettings).not.toHaveBeenCalled();
    });

    it('is locked while "Receber ligações" is off', async () => {
      given(captureInbox(ON, { enabled: false }), 'ENABLED');
      await mountPage();
      expect(stepStatus('capture')).toBe('Bloqueado: termine o passo 2');
      expect(byTestId('whatsapp-calls-capture').exists()).toBe(false);
    });

    it('agents only see the choices', async () => {
      isAdmin.value = false;
      await openCapture(ON);
      expect(
        byTestId('whatsapp-calls-capture-record').attributes('disabled')
      ).toBeDefined();
      expect(purposeField().attributes('disabled')).toBeDefined();
      expect(byTestId('whatsapp-calls-capture-save').exists()).toBe(false);
    });
  });
});
