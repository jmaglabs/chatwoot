import { flushPromises, mount } from '@vue/test-utils';
import { computed, ref } from 'vue';
import { beforeEach, describe, expect, it, vi } from 'vitest';
import WhatsappSecretField from '../WhatsappSecretField.vue';

const mocks = vi.hoisted(() => ({
  copy: vi.fn(),
  alert: vi.fn(),
  getSecret: vi.fn(),
}));

vi.mock('vue-i18n', () => ({ useI18n: () => ({ t: key => key }) }));
vi.mock('dashboard/composables', () => ({ useAlert: mocks.alert }));
vi.mock('shared/helpers/clipboard', () => ({
  copyTextToClipboard: mocks.copy,
}));
vi.mock('dashboard/api/inboxes', () => ({
  default: { getWhatsappSecret: mocks.getSecret },
}));

const inbox = ref({ id: 6 });
vi.mock('dashboard/composables/store', () => ({
  useMapGetter: () => computed(() => () => inbox.value),
}));

// Fictitious value, only for this spec.
const FAKE_SECRET = 'fake-secret-for-spec';

const mountField = (props = {}) =>
  mount(WhatsappSecretField, {
    props: { inboxId: 6, field: 'api_key', mask: '••••••••f00d', ...props },
  });

const input = wrapper =>
  wrapper.find('[data-test-id="whatsapp-secret-api_key"]');
const toggle = wrapper =>
  wrapper.find('[data-test-id="whatsapp-secret-api_key-toggle"]');
const copy = wrapper =>
  wrapper.find('[data-test-id="whatsapp-secret-api_key-copy"]');

describe('WhatsappSecretField', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    mocks.getSecret.mockResolvedValue({
      data: { field: 'api_key', value: FAKE_SECRET },
    });
  });

  it('starts hidden, empty and without asking the server', () => {
    const wrapper = mountField();

    expect(input(wrapper).attributes('type')).toBe('password');
    expect(input(wrapper).attributes('readonly')).toBeDefined();
    expect(input(wrapper).attributes('autocomplete')).toBe('off');
    expect(input(wrapper).attributes('placeholder')).toBe('••••••••f00d');
    expect(input(wrapper).element.value).toBe('');
    expect(mocks.getSecret).not.toHaveBeenCalled();
  });

  it('fetches the value on the eye click, shows it and hides it again', async () => {
    const wrapper = mountField();

    await toggle(wrapper).trigger('click');
    await flushPromises();

    expect(mocks.getSecret).toHaveBeenCalledWith(6, 'api_key');
    expect(input(wrapper).attributes('type')).toBe('text');
    expect(input(wrapper).element.value).toBe(FAKE_SECRET);

    await toggle(wrapper).trigger('click');
    await flushPromises();

    expect(input(wrapper).attributes('type')).toBe('password');
    expect(input(wrapper).element.value).toBe('');
  });

  it('copies the value fetched on demand, asking the server only once', async () => {
    const wrapper = mountField();

    await copy(wrapper).trigger('click');
    await flushPromises();
    await copy(wrapper).trigger('click');
    await flushPromises();

    expect(mocks.getSecret).toHaveBeenCalledTimes(1);
    expect(mocks.copy).toHaveBeenCalledWith(FAKE_SECRET);
    expect(mocks.alert).toHaveBeenCalledWith(
      'INBOX_MGMT.SETTINGS_POPUP.SECRET_FIELD.COPIED'
    );
    expect(input(wrapper).element.value).toBe('');
  });

  it('drops the revealed value when the inbox is loaded again, as after a token reset', async () => {
    const wrapper = mountField();
    await toggle(wrapper).trigger('click');
    await flushPromises();
    expect(input(wrapper).element.value).toBe(FAKE_SECRET);

    inbox.value = { id: 6 };
    await flushPromises();

    expect(input(wrapper).attributes('type')).toBe('password');
    expect(input(wrapper).element.value).toBe('');

    mocks.getSecret.mockResolvedValue({
      data: { field: 'api_key', value: 'new-fake-secret-for-spec' },
    });
    await copy(wrapper).trigger('click');
    await flushPromises();

    expect(mocks.copy).toHaveBeenCalledWith('new-fake-secret-for-spec');
  });

  it('warns and keeps the field hidden when the server refuses', async () => {
    mocks.getSecret.mockRejectedValue(new Error('403'));
    const wrapper = mountField();

    await toggle(wrapper).trigger('click');
    await flushPromises();
    await copy(wrapper).trigger('click');
    await flushPromises();

    expect(input(wrapper).attributes('type')).toBe('password');
    expect(mocks.copy).not.toHaveBeenCalled();
    expect(mocks.alert).toHaveBeenCalledWith(
      'INBOX_MGMT.SETTINGS_POPUP.SECRET_FIELD.ERROR'
    );
  });
});
