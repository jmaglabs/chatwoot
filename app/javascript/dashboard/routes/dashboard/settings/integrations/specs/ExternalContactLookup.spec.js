import { mount, flushPromises } from '@vue/test-utils';
import ExternalContactLookup from '../ExternalContactLookup.vue';
import ExternalContactLookupAPI from 'dashboard/api/integrations/externalContactLookup';
import { copyTextToClipboard } from 'shared/helpers/clipboard';

const mocks = vi.hoisted(() => ({ dispatch: vi.fn(), alert: vi.fn() }));

vi.mock('dashboard/composables/store', () => ({
  useStore: () => ({ dispatch: mocks.dispatch }),
}));
vi.mock('dashboard/composables', () => ({ useAlert: mocks.alert }));
vi.mock('shared/helpers/clipboard', () => ({
  copyTextToClipboard: vi.fn(() => Promise.resolve()),
}));
vi.mock('dashboard/api/integrations/externalContactLookup', () => ({
  default: {
    get: vi.fn(),
    update: vi.fn(),
    regenerateToken: vi.fn(),
    test: vi.fn(),
  },
}));
vi.mock(
  'dashboard/routes/dashboard/settings/components/BaseSettingsHeader.vue',
  () => ({ default: { template: '<header />' } })
);

// Fictitious values only.
const TOKEN = 'tok_ficticio_0123456789abcdef';
const SAVED = {
  available: true,
  configured: true,
  enabled: true,
  system_name: 'CRM Exemplo',
  endpoint_url: 'https://crm.example.com/api/chatwoot/lookup',
  access_token: TOKEN,
  updated_at: '2026-12-17T12:00:00Z',
};

const DialogStub = {
  name: 'Dialog',
  emits: ['confirm'],
  methods: { open: vi.fn(), close: vi.fn() },
  template: '<div data-testid="dialog" />',
};

const mountPage = async () => {
  const wrapper = mount(ExternalContactLookup, {
    global: {
      stubs: {
        SettingsLayout: {
          template: '<div><slot name="header"/><slot name="body"/></div>',
        },
        Dialog: DialogStub,
      },
    },
  });
  await flushPromises();
  return wrapper;
};

const byTestId = (wrapper, id) => wrapper.find(`[data-testid="${id}"]`);
const field = (wrapper, key) =>
  wrapper.find(`input[placeholder="EXTERNAL_CONTACT_LOOKUP.FORM.${key}"]`);

describe('External contact lookup settings', () => {
  beforeEach(() => {
    mocks.dispatch.mockReset().mockResolvedValue();
    mocks.alert.mockReset();
    ExternalContactLookupAPI.get.mockResolvedValue({ data: SAVED });
  });

  it('explains that the feature is unavailable without encryption keys', async () => {
    ExternalContactLookupAPI.get.mockResolvedValue({
      data: { ...SAVED, available: false, access_token: null },
    });
    const wrapper = await mountPage();

    expect(byTestId(wrapper, 'external-lookup-unavailable').exists()).toBe(
      true
    );
    expect(byTestId(wrapper, 'external-lookup-save').exists()).toBe(false);
    expect(wrapper.html()).not.toContain(TOKEN);
  });

  it('loads the saved settings and masks the token', async () => {
    const wrapper = await mountPage();

    expect(field(wrapper, 'SYSTEM_NAME_PLACEHOLDER').element.value).toBe(
      'CRM Exemplo'
    );
    expect(field(wrapper, 'ENDPOINT_URL_PLACEHOLDER').element.value).toBe(
      SAVED.endpoint_url
    );
    expect(byTestId(wrapper, 'external-lookup-token').text()).not.toContain(
      TOKEN
    );
  });

  it('validates the form before saving', async () => {
    const wrapper = await mountPage();
    await field(wrapper, 'SYSTEM_NAME_PLACEHOLDER').setValue('');
    await field(wrapper, 'ENDPOINT_URL_PLACEHOLDER').setValue(
      'crm.example.com'
    );
    await byTestId(wrapper, 'external-lookup-save').trigger('click');

    expect(ExternalContactLookupAPI.update).not.toHaveBeenCalled();
    expect(wrapper.text()).toContain(
      'EXTERNAL_CONTACT_LOOKUP.FORM.SYSTEM_NAME_REQUIRED'
    );
    expect(wrapper.text()).toContain(
      'EXTERNAL_CONTACT_LOOKUP.FORM.ENDPOINT_URL_INVALID'
    );
  });

  it('saves the settings and refreshes the integration list', async () => {
    ExternalContactLookupAPI.update.mockResolvedValue({
      data: { ...SAVED, system_name: 'ERP Exemplo' },
    });
    const wrapper = await mountPage();
    await field(wrapper, 'SYSTEM_NAME_PLACEHOLDER').setValue(' ERP Exemplo ');
    await byTestId(wrapper, 'external-lookup-save').trigger('click');
    await flushPromises();

    expect(ExternalContactLookupAPI.update).toHaveBeenCalledWith({
      enabled: true,
      systemName: 'ERP Exemplo',
      endpointUrl: SAVED.endpoint_url,
    });
    expect(mocks.dispatch).toHaveBeenCalledWith('integrations/get');
    expect(mocks.alert).toHaveBeenCalledWith(
      'EXTERNAL_CONTACT_LOOKUP.FORM.SAVED'
    );
  });

  it('shows the reason the server refused the URL', async () => {
    ExternalContactLookupAPI.update.mockRejectedValue({
      response: { data: { message: 'O endereço precisa usar https.' } },
    });
    const wrapper = await mountPage();
    await byTestId(wrapper, 'external-lookup-save').trigger('click');
    await flushPromises();

    expect(byTestId(wrapper, 'external-lookup-save-error').text()).toBe(
      'O endereço precisa usar https.'
    );
  });

  it('regenerates the token only after confirmation', async () => {
    ExternalContactLookupAPI.regenerateToken.mockResolvedValue({
      data: { ...SAVED, access_token: 'tok_ficticio_novo_9876543210' },
    });
    const wrapper = await mountPage();
    await byTestId(wrapper, 'external-lookup-regenerate').trigger('click');
    expect(ExternalContactLookupAPI.regenerateToken).not.toHaveBeenCalled();

    wrapper.findComponent(DialogStub).vm.$emit('confirm');
    await flushPromises();

    expect(ExternalContactLookupAPI.regenerateToken).toHaveBeenCalled();
    expect(byTestId(wrapper, 'external-lookup-token').text()).toContain(
      'tok_ficticio_novo_9876543210'
    );
  });

  it('asks for at least one test value', async () => {
    const wrapper = await mountPage();
    await byTestId(wrapper, 'external-lookup-test').trigger('click');

    expect(ExternalContactLookupAPI.test).not.toHaveBeenCalled();
    expect(wrapper.text()).toContain(
      'EXTERNAL_CONTACT_LOOKUP.TEST.MISSING_TEST_DATA'
    );
  });

  it('runs a test and previews the record with its warnings', async () => {
    ExternalContactLookupAPI.test.mockResolvedValue({
      data: {
        status: 'found',
        data: { found: true, name: 'Maria Exemplo', fields: [] },
        warnings: [{ code: 'unknown_color', position: 2 }],
        sent_params: ['phone'],
        duration_ms: 120,
      },
    });
    const wrapper = await mountPage();
    await wrapper.find('input[type="tel"]').setValue('+55 11 90000-0000');
    await byTestId(wrapper, 'external-lookup-test').trigger('click');
    await flushPromises();

    expect(ExternalContactLookupAPI.test).toHaveBeenCalledWith({
      phone: '+55 11 90000-0000',
      email: '',
      identifier: '',
    });
    const result = byTestId(wrapper, 'external-lookup-test-result');
    expect(result.text()).toContain(
      'EXTERNAL_CONTACT_LOOKUP.TEST.RESULT_FOUND'
    );
    expect(result.text()).toContain(
      'EXTERNAL_CONTACT_LOOKUP.WARNINGS.unknown_color'
    );
    expect(result.text()).toContain('Maria Exemplo');
  });

  it('explains a failed test in plain words', async () => {
    ExternalContactLookupAPI.test.mockResolvedValue({
      data: {
        status: 'error',
        error_code: 'unauthorized',
        http_status: 401,
        sent_params: ['phone'],
        duration_ms: 80,
      },
    });
    const wrapper = await mountPage();
    await wrapper.find('input[type="tel"]').setValue('+5511900000000');
    await byTestId(wrapper, 'external-lookup-test').trigger('click');
    await flushPromises();

    expect(byTestId(wrapper, 'external-lookup-test-result').text()).toContain(
      'EXTERNAL_CONTACT_LOOKUP.ERRORS.unauthorized'
    );
  });

  it('copies AI instructions without the real token', async () => {
    const wrapper = await mountPage();
    await byTestId(wrapper, 'external-lookup-copy-ai').trigger('click');
    await flushPromises();

    const copied = copyTextToClipboard.mock.calls.at(-1)[0];
    expect(copied).toContain(SAVED.endpoint_url);
    expect(copied).not.toContain(TOKEN);
    expect(mocks.alert).toHaveBeenCalledWith(
      'EXTERNAL_CONTACT_LOOKUP.GUIDE.COPY_AI_DONE'
    );
  });
});
