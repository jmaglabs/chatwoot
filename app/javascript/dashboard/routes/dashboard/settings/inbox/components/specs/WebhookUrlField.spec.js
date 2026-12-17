import { mount } from '@vue/test-utils';
import { describe, expect, it, vi } from 'vitest';
import WebhookUrlField from '../WebhookUrlField.vue';

const mocks = vi.hoisted(() => ({ copy: vi.fn(), alert: vi.fn() }));

vi.mock('vue-i18n', () => ({ useI18n: () => ({ t: key => key }) }));
vi.mock('dashboard/composables', () => ({ useAlert: mocks.alert }));
vi.mock('shared/helpers/clipboard', () => ({
  copyTextToClipboard: mocks.copy,
}));

describe('WebhookUrlField', () => {
  it('shows the whole URL and copies it', async () => {
    const url = 'https://chat.example.test/webhooks/whatsapp';
    const wrapper = mount(WebhookUrlField, { props: { url } });

    expect(wrapper.find('[data-test-id="webhook-url"]').text()).toBe(url);
    await wrapper.find('[data-test-id="webhook-url-copy"]').trigger('click');

    expect(mocks.copy).toHaveBeenCalledWith(url);
    expect(mocks.alert).toHaveBeenCalledWith(
      'INBOX_MGMT.ADD.WHATSAPP.API_CALLBACK.URL_COPIED'
    );
  });
});
