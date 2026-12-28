import { mount, flushPromises } from '@vue/test-utils';
import MetaTokenCard from '../MetaTokenCard.vue';
import MetaCapiAPI from 'dashboard/api/metaCapi';

const { alert } = vi.hoisted(() => ({ alert: vi.fn() }));

vi.mock('dashboard/composables', () => ({ useAlert: alert }));
vi.mock('dashboard/api/metaCapi', () => ({
  default: {
    getSettings: vi.fn(),
    updateSettings: vi.fn(),
    checkToken: vi.fn(),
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
      '<div v-if="isOpen"><button class="dialog-confirm" @click="$emit(\'confirm\')">{{ confirmButtonLabel }}</button></div>',
  },
}));

// Fictional data only: no real token and no call to Meta.
const settingsData = (overrides = {}) => ({
  module_enabled: true,
  token_configured: false,
  token_hint: null,
  token_status: 'missing',
  token_error: null,
  token_checked_at: null,
  required_permissions: ['whatsapp_business_management'],
  ads: null,
  ...overrides,
});
const configured = (overrides = {}) =>
  settingsData({
    token_configured: true,
    token_hint: 'f4k3',
    token_status: 'ok',
    ...overrides,
  });

const mountCard = async data => {
  if (data) MetaCapiAPI.getSettings.mockResolvedValueOnce({ data });
  const wrapper = mount(MetaTokenCard, {
    global: { stubs: { Spinner: true } },
    attachTo: document.body,
  });
  await flushPromises();
  return wrapper;
};
const byTestId = (wrapper, id) => wrapper.get(`[data-testid="${id}"]`);
const shown = (wrapper, id) => wrapper.find(`[data-testid="${id}"]`).exists();

describe('Meta token card in Integrações', () => {
  beforeEach(() => vi.clearAllMocks());

  it('saves the token without keeping it on screen', async () => {
    MetaCapiAPI.updateSettings.mockResolvedValue({ data: configured() });
    const wrapper = await mountCard(settingsData());

    const input = wrapper.get('input[data-testid="meta-token-input"]');
    expect(input.attributes('type')).toBe('password');
    await input.setValue('  [TESTE]-token  ');
    await byTestId(wrapper, 'meta-token-form').trigger('submit');
    await flushPromises();

    expect(MetaCapiAPI.updateSettings).toHaveBeenCalledWith({
      token: '[TESTE]-token',
    });
    expect(shown(wrapper, 'meta-token-input')).toBe(false);
    expect(wrapper.html()).not.toContain('[TESTE]-token');
    expect(byTestId(wrapper, 'meta-token-status').text()).toBe(
      'META_CAPI.TOKEN.STATUSES.ok'
    );
    expect(byTestId(wrapper, 'meta-token-hint').text()).toBe(
      'INTEGRATION_SETTINGS.CREDENTIALS.ADS.TOKEN_HINT'
    );
    wrapper.unmount();
  });

  it('shows the error of Meta when saving fails', async () => {
    MetaCapiAPI.updateSettings.mockRejectedValue({
      response: { data: { message: 'Token inválido' } },
    });
    const wrapper = await mountCard(settingsData());

    await wrapper
      .get('input[data-testid="meta-token-input"]')
      .setValue('[TESTE]');
    await byTestId(wrapper, 'meta-token-form').trigger('submit');
    await flushPromises();

    expect(byTestId(wrapper, 'meta-token-save-error').text()).toBe(
      'Token inválido'
    );
    wrapper.unmount();
  });

  it('checks the saved token with Meta', async () => {
    MetaCapiAPI.checkToken.mockResolvedValue({
      data: configured({ token_status: 'invalid', token_error: 'Expirado' }),
    });
    const wrapper = await mountCard(configured());

    await byTestId(wrapper, 'meta-token-check').trigger('click');
    await flushPromises();

    expect(MetaCapiAPI.checkToken).toHaveBeenCalledTimes(1);
    expect(byTestId(wrapper, 'meta-token-status').text()).toBe(
      'META_CAPI.TOKEN.STATUSES.invalid'
    );
    expect(byTestId(wrapper, 'meta-token-error').text()).toBe('Expirado');
    wrapper.unmount();
  });

  it('replaces the token only when asked, and can cancel', async () => {
    const wrapper = await mountCard(configured());
    expect(shown(wrapper, 'meta-token-form')).toBe(false);

    await byTestId(wrapper, 'meta-token-replace').trigger('click');
    expect(shown(wrapper, 'meta-token-form')).toBe(true);
    await byTestId(wrapper, 'meta-token-cancel').trigger('click');
    expect(shown(wrapper, 'meta-token-form')).toBe(false);
    expect(MetaCapiAPI.updateSettings).not.toHaveBeenCalled();
    wrapper.unmount();
  });

  it('asks before removing the token', async () => {
    MetaCapiAPI.updateSettings.mockResolvedValue({ data: settingsData() });
    const wrapper = await mountCard(configured());

    await byTestId(wrapper, 'meta-token-remove').trigger('click');
    expect(MetaCapiAPI.updateSettings).not.toHaveBeenCalled();
    await wrapper.get('.dialog-confirm').trigger('click');
    await flushPromises();

    expect(MetaCapiAPI.updateSettings).toHaveBeenCalledWith({
      remove_token: true,
    });
    expect(alert).toHaveBeenCalledWith('META_CAPI.TOKEN.REMOVED');
    expect(shown(wrapper, 'meta-token-form')).toBe(true);
    wrapper.unmount();
  });

  it('counts the token as fine for the ads with the Conversions API off', async () => {
    const wrapper = await mountCard(
      configured({
        module_enabled: false,
        token_status: 'missing_permission',
        token_error: 'whatsapp_business_management',
        ads: { required_permission: 'ads_read', accounts: [] },
      })
    );

    expect(byTestId(wrapper, 'meta-token-status').text()).toBe(
      'META_CAPI.TOKEN.STATUSES.ok'
    );
    expect(shown(wrapper, 'meta-token-error')).toBe(false);
    wrapper.unmount();
  });

  it('says that the ads already use the Instagram login', async () => {
    const wrapper = await mountCard(
      settingsData({
        ads: { login: { inbox_name: 'Loja', status: 'ok' }, accounts: [] },
      })
    );

    expect(byTestId(wrapper, 'meta-token-login').text()).toBe(
      'META_CAPI.TOKEN.ADS_LOGIN'
    );
    wrapper.unmount();
  });

  it('offers to load again when it fails', async () => {
    MetaCapiAPI.getSettings.mockRejectedValueOnce(new Error('x'));
    const wrapper = await mountCard();
    expect(shown(wrapper, 'credential-load-error')).toBe(true);

    MetaCapiAPI.getSettings.mockResolvedValueOnce({ data: settingsData() });
    await byTestId(wrapper, 'credential-retry').trigger('click');
    await flushPromises();
    expect(shown(wrapper, 'meta-token')).toBe(true);
    wrapper.unmount();
  });
});
