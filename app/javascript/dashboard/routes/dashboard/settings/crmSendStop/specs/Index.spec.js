import { mount, flushPromises } from '@vue/test-utils';
import CrmSendStopPage from '../Index.vue';
import CrmSendStopAPI from 'dashboard/api/crmSendStop';

const { alert } = vi.hoisted(() => ({ alert: vi.fn() }));

vi.mock('dashboard/composables', () => ({ useAlert: alert }));
vi.mock('dashboard/api/crmSendStop', () => ({
  default: {
    getSettings: vi.fn(),
    updateSettings: vi.fn(),
    pause: vi.fn(),
    resume: vi.fn(),
  },
}));
vi.mock('../../components/BaseSettingsHeader.vue', () => ({
  default: {
    props: ['title', 'description'],
    template: '<h1>{{ title }}</h1>',
  },
}));
vi.mock('dashboard/components-next/dialog/Dialog.vue', () => ({
  default: {
    props: ['title', 'description', 'confirmButtonLabel', 'isLoading'],
    emits: ['confirm', 'close'],
    data: () => ({ isOpen: false }),
    methods: {
      open() {
        this.isOpen = true;
      },
      close() {
        this.isOpen = false;
      },
    },
    template:
      '<div v-if="isOpen"><p class="dialog-description">{{ description }}</p><button class="dialog-confirm" @click="$emit(\'confirm\')">{{ confirmButtonLabel }}</button></div>',
  },
}));

const DEFAULTS = ['SAIR', 'PARAR', 'STOP', 'CANCELAR'];

const activeSettings = (overrides = {}) => ({
  opt_out_keywords: [...DEFAULTS],
  default_keywords: [...DEFAULTS],
  opt_out_enabled: true,
  paused: false,
  paused_at: null,
  paused_by: null,
  pause_reason: null,
  queued_count: 3,
  opted_out_count: 2,
  updated_at: null,
  ...overrides,
});

const pausedSettings = (overrides = {}) =>
  activeSettings({
    paused: true,
    paused_at: '2026-12-16T12:00:00Z',
    paused_by: { id: 1, name: 'Ana Admin' },
    pause_reason: 'Mensagem errada',
    ...overrides,
  });

const mountPage = async () => {
  const wrapper = mount(CrmSendStopPage, {
    global: { stubs: { Spinner: true, Icon: true } },
    attachTo: document.body,
  });
  await flushPromises();
  return wrapper;
};

const byTestId = (wrapper, id) => wrapper.get(`[data-testid="${id}"]`);
const keywordTexts = wrapper =>
  wrapper.findAll('[data-testid="send-stop-keyword"]').map(item => item.text());

describe('CrmSendStop settings page', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    CrmSendStopAPI.getSettings.mockResolvedValue({ data: activeSettings() });
  });

  it('shows the pause button and the keywords when sends are running', async () => {
    const wrapper = await mountPage();

    expect(CrmSendStopAPI.getSettings).toHaveBeenCalled();
    expect(wrapper.find('[data-testid="send-stop-paused"]').exists()).toBe(
      false
    );
    // NextButton is a global stub in vitest.setup.js, so the label is an attribute.
    expect(byTestId(wrapper, 'send-stop-pause').attributes('label')).toBe(
      'CRM_SEND_STOP.PAUSE.BUTTON'
    );
    expect(keywordTexts(wrapper)).toEqual(DEFAULTS);
    expect(
      byTestId(wrapper, 'send-stop-detection').attributes('aria-checked')
    ).toBe('true');
    wrapper.unmount();
  });

  it('asks for confirmation before pausing and sends the reason', async () => {
    CrmSendStopAPI.pause.mockResolvedValue({ data: pausedSettings() });
    const wrapper = await mountPage();

    await wrapper
      .get('input[data-testid="send-stop-reason"]')
      .setValue('  Mensagem errada  ');
    await byTestId(wrapper, 'send-stop-pause').trigger('click');
    expect(CrmSendStopAPI.pause).not.toHaveBeenCalled();

    await wrapper.get('.dialog-confirm').trigger('click');
    await flushPromises();

    expect(CrmSendStopAPI.pause).toHaveBeenCalledWith('Mensagem errada');
    expect(alert).toHaveBeenCalledWith('CRM_SEND_STOP.PAUSE.PAUSED_SUCCESS');
    const banner = byTestId(wrapper, 'send-stop-paused');
    expect(banner.classes()).toContain('bg-n-amber-3');
    expect(banner.text()).toContain('CRM_SEND_STOP.PAUSE.PAUSED_TITLE');
    expect(wrapper.find('[data-testid="send-stop-pause"]').exists()).toBe(
      false
    );
    wrapper.unmount();
  });

  it('shows the paused state with who paused and lets an admin resume', async () => {
    CrmSendStopAPI.getSettings.mockResolvedValue({ data: pausedSettings() });
    CrmSendStopAPI.resume.mockResolvedValue({ data: activeSettings() });
    const wrapper = await mountPage();

    expect(byTestId(wrapper, 'send-stop-paused-by').text()).toContain(
      'CRM_SEND_STOP.PAUSE.PAUSED_BY'
    );
    expect(
      wrapper.get('input[data-testid="send-stop-reason"]').element.value
    ).toBe('Mensagem errada');

    await byTestId(wrapper, 'send-stop-resume').trigger('click');
    expect(CrmSendStopAPI.resume).not.toHaveBeenCalled();
    await wrapper.get('.dialog-confirm').trigger('click');
    await flushPromises();

    expect(CrmSendStopAPI.resume).toHaveBeenCalled();
    expect(alert).toHaveBeenCalledWith('CRM_SEND_STOP.PAUSE.RESUMED_SUCCESS');
    expect(wrapper.find('[data-testid="send-stop-paused"]').exists()).toBe(
      false
    );
    wrapper.unmount();
  });

  it('updates only the reason while paused', async () => {
    CrmSendStopAPI.getSettings.mockResolvedValue({ data: pausedSettings() });
    CrmSendStopAPI.updateSettings.mockResolvedValue({
      data: pausedSettings({ pause_reason: 'Outro motivo' }),
    });
    const wrapper = await mountPage();

    await wrapper
      .get('input[data-testid="send-stop-reason"]')
      .setValue('Outro motivo');
    await byTestId(wrapper, 'send-stop-save-reason').trigger('click');
    await flushPromises();

    expect(CrmSendStopAPI.updateSettings).toHaveBeenCalledWith({
      pause_reason: 'Outro motivo',
    });
    wrapper.unmount();
  });

  it('adds, removes and saves keywords with the detection switch', async () => {
    CrmSendStopAPI.updateSettings.mockImplementation(data =>
      Promise.resolve({ data: activeSettings(data) })
    );
    const wrapper = await mountPage();

    await wrapper
      .get('input[data-testid="send-stop-new-keyword"]')
      .setValue(' descadastrar ');
    await byTestId(wrapper, 'send-stop-add-form').trigger('submit');
    await byTestId(wrapper, 'send-stop-remove-STOP').trigger('click');
    await byTestId(wrapper, 'send-stop-detection').trigger('click');
    await byTestId(wrapper, 'send-stop-save-keywords').trigger('click');
    await flushPromises();

    expect(CrmSendStopAPI.updateSettings).toHaveBeenCalledWith({
      opt_out_keywords: ['SAIR', 'PARAR', 'CANCELAR', 'DESCADASTRAR'],
      opt_out_enabled: false,
    });
    expect(alert).toHaveBeenCalledWith('CRM_SEND_STOP.KEYWORDS.SAVED');
    expect(keywordTexts(wrapper)).toEqual([
      'SAIR',
      'PARAR',
      'CANCELAR',
      'DESCADASTRAR',
    ]);
    wrapper.unmount();
  });

  it('refuses a duplicate keyword ignoring accents and punctuation', async () => {
    const wrapper = await mountPage();

    await wrapper
      .get('input[data-testid="send-stop-new-keyword"]')
      .setValue('Sáir!');
    await byTestId(wrapper, 'send-stop-add-form').trigger('submit');

    expect(byTestId(wrapper, 'send-stop-keyword-error').text()).toBe(
      'CRM_SEND_STOP.KEYWORDS.DUPLICATE'
    );
    expect(keywordTexts(wrapper)).toEqual(DEFAULTS);
    wrapper.unmount();
  });

  it('restores the default keywords', async () => {
    CrmSendStopAPI.getSettings.mockResolvedValue({
      data: activeSettings({ opt_out_keywords: [] }),
    });
    const wrapper = await mountPage();

    expect(byTestId(wrapper, 'send-stop-keywords-empty').exists()).toBe(true);
    await byTestId(wrapper, 'send-stop-restore').trigger('click');

    expect(keywordTexts(wrapper)).toEqual(DEFAULTS);
    wrapper.unmount();
  });

  it('shows the server message when saving fails', async () => {
    CrmSendStopAPI.updateSettings.mockRejectedValue({
      response: { data: { message: 'Use no máximo 30 palavras de saída.' } },
    });
    const wrapper = await mountPage();

    await byTestId(wrapper, 'send-stop-save-keywords').trigger('click');
    await flushPromises();

    expect(byTestId(wrapper, 'send-stop-keywords-error').text()).toBe(
      'Use no máximo 30 palavras de saída.'
    );
    wrapper.unmount();
  });

  it('offers a retry when loading fails', async () => {
    CrmSendStopAPI.getSettings.mockRejectedValueOnce(new Error('offline'));
    const wrapper = await mountPage();

    await byTestId(wrapper, 'send-stop-retry').trigger('click');
    await flushPromises();

    expect(CrmSendStopAPI.getSettings).toHaveBeenCalledTimes(2);
    expect(byTestId(wrapper, 'send-stop-keywords').exists()).toBe(true);
    wrapper.unmount();
  });
});
