import { flushPromises, mount } from '@vue/test-utils';
import WhatsappMetaAppField from '../WhatsappMetaAppField.vue';
import InboxHealthAPI from 'dashboard/api/inboxHealth';
import { useAlert } from 'dashboard/composables';

vi.mock('dashboard/api/inboxHealth', () => ({
  default: { getMetaApp: vi.fn(), updateMetaApp: vi.fn() },
}));

vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));

vi.mock('vue-i18n', () => ({
  useI18n: () => ({
    t: (key, values) => (values ? `${key} ${JSON.stringify(values)}` : key),
  }),
}));

const PREFIX = 'INBOX_MGMT.SETTINGS_POPUP';

const mountField = async (data, modelValue = '') => {
  InboxHealthAPI.getMetaApp.mockResolvedValue({ data });
  const wrapper = mount(WhatsappMetaAppField, {
    props: {
      inboxId: 14,
      modelValue,
      'onUpdate:modelValue': value => wrapper.setProps({ modelValue: value }),
    },
    global: {
      stubs: {
        'woot-input': {
          props: ['modelValue'],
          emits: ['update:modelValue'],
          template:
            '<input :value="modelValue" @input="$emit(\'update:modelValue\', $event.target.value)" />',
        },
        NextButton: {
          template: '<button v-bind="$attrs"><slot /></button>',
        },
      },
    },
  });
  await flushPromises();
  return wrapper;
};

const input = wrapper => wrapper.get('input');
const saveButton = wrapper =>
  wrapper.get('[data-testid="whatsapp-meta-app-save"]');

describe('WhatsappMetaAppField', () => {
  beforeEach(() => {
    InboxHealthAPI.getMetaApp.mockReset();
    InboxHealthAPI.updateMetaApp.mockReset();
    useAlert.mockReset();
  });

  it('fills the App ID read from the token, with the app name', async () => {
    const wrapper = await mountField({
      app_id: '3003',
      app_name: 'App QA',
      source: 'token',
      editable: true,
      token_app: null,
    });

    expect(InboxHealthAPI.getMetaApp).toHaveBeenCalledWith(14);
    expect(wrapper.props('modelValue')).toBe('3003');
    const info = wrapper.get('[data-testid="whatsapp-meta-app-info"]').text();
    expect(info).toContain('"name":"App QA"');
    expect(info).toContain(`${PREFIX}.WHATSAPP_META_APP_FROM_TOKEN`);
    expect(saveButton(wrapper).attributes('disabled')).toBeUndefined();
  });

  it('warns when the token belongs to another app than the saved one', async () => {
    const wrapper = await mountField({
      app_id: '4004',
      app_name: 'Outro',
      source: 'saved',
      token_app: { id: '3003', name: 'App QA' },
    });

    expect(
      wrapper.get('[data-testid="whatsapp-meta-app-token-other"]').text()
    ).toContain('App QA (ID 3003)');
    expect(saveButton(wrapper).attributes('disabled')).toBeDefined();
  });

  it('refuses an App ID with letters', async () => {
    const wrapper = await mountField({ app_id: null, source: null });

    await input(wrapper).setValue('12ab');

    expect(
      wrapper.find('[data-testid="whatsapp-meta-app-invalid"]').exists()
    ).toBe(true);
    expect(saveButton(wrapper).attributes('disabled')).toBeDefined();
  });

  it('saves the App ID and tells whether the saved secret is of that app', async () => {
    const wrapper = await mountField({
      app_id: '3003',
      app_name: 'App QA',
      source: 'saved',
    });
    InboxHealthAPI.updateMetaApp.mockResolvedValue({
      data: {
        app_id: '4004',
        app_name: 'Outro',
        source: 'saved',
        secret_matches: false,
      },
    });

    await input(wrapper).setValue(' 4004 ');
    await saveButton(wrapper).trigger('click');
    await flushPromises();

    expect(InboxHealthAPI.updateMetaApp).toHaveBeenCalledWith(14, {
      app_id: '4004',
    });
    expect(
      wrapper.get('[data-testid="whatsapp-meta-app-secret-result"]').text()
    ).toBe(`${PREFIX}.WHATSAPP_META_APP_SECRET_NOT_MATCHES`);
    expect(useAlert).toHaveBeenCalledWith(
      `${PREFIX}.WHATSAPP_META_APP_SAVE_SUCCESS`
    );
  });

  it('still lets the App ID be typed when Meta does not answer', async () => {
    InboxHealthAPI.getMetaApp.mockRejectedValue(new Error('down'));
    const wrapper = mount(WhatsappMetaAppField, {
      props: { inboxId: 14 },
      global: { stubs: { 'woot-input': true, NextButton: true } },
    });
    await flushPromises();

    expect(
      wrapper.find('[data-testid="whatsapp-meta-app-load-error"]').exists()
    ).toBe(true);
  });
});
