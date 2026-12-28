import { flushPromises, mount } from '@vue/test-utils';
import WhatsAppOptions from '../WhatsAppOptions.vue';

vi.mock('dashboard/composables/store', () => ({
  useMapGetter: () => ({ __v_isRef: true, value: { isFetching: false } }),
}));

const TEMPLATE = {
  name: 'welcome',
  language: 'en',
  components: [{ type: 'BODY', text: 'Hi there' }],
};

describe('WhatsAppOptions', () => {
  let wrapper;
  const hide = vi.fn();
  const card = () => wrapper.find('[title="welcome"]');

  beforeEach(async () => {
    hide.mockClear();
    wrapper = mount(WhatsAppOptions, {
      props: { inboxId: 1 },
      attachTo: document.body,
      global: {
        stubs: {
          Popover: {
            template: '<div><slot name="content" :hide="hide" /></div>',
            setup: () => ({ hide }),
          },
          TemplateList: {
            emits: ['select'],
            template:
              '<div><button title="welcome" @click="$emit(\'select\', template)" /></div>',
            setup: () => ({ template: TEMPLATE }),
          },
        },
      },
    });
    card().element.focus();
    await card().trigger('click');
    await flushPromises();
  });
  afterEach(() => wrapper.unmount());

  it('is ready to send a template without fields', async () => {
    const send = wrapper.find('[data-template-send]');
    expect(document.activeElement).toBe(send.element);

    await send.trigger('keydown', { key: 'Enter' });
    expect(wrapper.emitted('sendMessage')).toHaveLength(1);
    expect(hide).toHaveBeenCalledTimes(1);
  });

  it('goes back to the card that was chosen', async () => {
    await wrapper.find('[data-template-back]').trigger('click');
    await flushPromises();

    expect(wrapper.find('[data-template-send]').exists()).toBe(false);
    expect(document.activeElement).toBe(card().element);
  });
});
