import { mount } from '@vue/test-utils';
import WebhookForm from '../WebhookForm.vue';

vi.mock('dashboard/composables/useConfig', () => ({
  useConfig: () => ({ inboxEventsEnabled: false }),
}));

const WEBHOOK_URL = 'https://signal.example.com/v1/webhooks/abc';

const mountForm = (value = {}) =>
  mount(WebhookForm, { props: { value, submitLabel: 'Save' } });

const fillRequiredFields = async wrapper => {
  await wrapper.find('input[name="url"]').setValue(WEBHOOK_URL);
  await wrapper
    .find('input[type="checkbox"][value="message_created"]')
    .setValue(true);
};

const chooseFormat = (wrapper, format) =>
  wrapper.find('select[name="payload_format"]').setValue(format);

const isSubmitDisabled = wrapper =>
  wrapper.find('button[type="submit"]').attributes('disabled') !== undefined;

describe('WebhookForm', () => {
  it('sends the Chatwoot format by default, without a signing secret', async () => {
    const wrapper = mountForm();
    await fillRequiredFields(wrapper);
    await wrapper.find('form').trigger('submit');

    expect(wrapper.emitted('submit')[0][0]).toEqual({
      url: WEBHOOK_URL,
      name: '',
      subscriptions: ['message_created'],
      payload_format: 'chatwoot',
    });
  });

  it('sends the OpenBot format with the pasted secret', async () => {
    const wrapper = mountForm();
    await fillRequiredFields(wrapper);
    await chooseFormat(wrapper, 'openbot');
    await wrapper
      .find('input[name="signing_secret"]')
      .setValue('  routine-secret-0123456789  ');
    await wrapper.find('form').trigger('submit');

    expect(wrapper.emitted('submit')[0][0]).toEqual({
      url: WEBHOOK_URL,
      name: '',
      subscriptions: ['message_created'],
      payload_format: 'openbot',
      signing_secret: 'routine-secret-0123456789',
    });
  });

  it('blocks a new OpenBot webhook until a long enough secret is pasted', async () => {
    const wrapper = mountForm();
    await fillRequiredFields(wrapper);
    expect(isSubmitDisabled(wrapper)).toBe(false);

    await chooseFormat(wrapper, 'openbot');
    expect(isSubmitDisabled(wrapper)).toBe(true);

    await wrapper.find('input[name="signing_secret"]').setValue('too-short');
    expect(isSubmitDisabled(wrapper)).toBe(true);

    await wrapper
      .find('input[name="signing_secret"]')
      .setValue('routine-secret-0123456789');
    expect(isSubmitDisabled(wrapper)).toBe(false);
  });

  it('keeps the saved secret when an OpenBot webhook is edited', async () => {
    const wrapper = mountForm({
      url: WEBHOOK_URL,
      name: 'Nova',
      subscriptions: ['message_created'],
      payload_format: 'openbot',
      signing_secret_set: true,
    });
    expect(isSubmitDisabled(wrapper)).toBe(false);

    await wrapper.find('form').trigger('submit');

    const webhook = wrapper.emitted('submit')[0][0];
    expect(webhook.payload_format).toBe('openbot');
    expect(webhook).not.toHaveProperty('signing_secret');
  });

  it('hides the Chatwoot secret while OpenBot is chosen', async () => {
    const wrapper = mountForm({
      url: WEBHOOK_URL,
      subscriptions: ['message_created'],
      payload_format: 'chatwoot',
      secret: 'chatwoot-generated-secret',
    });
    const secretLabel = 'INTEGRATION_SETTINGS.WEBHOOK.SECRET.LABEL';
    expect(wrapper.text()).toContain(secretLabel);

    await chooseFormat(wrapper, 'openbot');

    expect(wrapper.text()).not.toContain(secretLabel);
    expect(wrapper.find('input[name="signing_secret"]').exists()).toBe(true);
  });
});
