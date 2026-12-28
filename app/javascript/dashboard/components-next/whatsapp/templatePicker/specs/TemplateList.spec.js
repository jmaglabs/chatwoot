import { flushPromises, mount } from '@vue/test-utils';
import { createStore } from 'vuex';
import { withFullI18n } from 'test-i18n';
import WhatsappTemplatesAPI from 'dashboard/api/whatsappTemplates';
import TemplateList from '../TemplateList.vue';

withFullI18n();

const { can, useAlert } = vi.hoisted(() => ({
  can: vi.fn(),
  useAlert: vi.fn(),
}));
vi.mock('dashboard/composables/usePolicy', () => ({
  usePolicy: () => ({ can }),
}));
vi.mock('dashboard/composables', () => ({ useAlert }));
vi.mock('dashboard/api/whatsappTemplates', () => ({
  default: { getUsage: vi.fn() },
}));

const template = (id, name, text, buttons) => ({
  id,
  name,
  language: 'en',
  category: 'UTILITY',
  components: [
    { type: 'BODY', text },
    ...(buttons ? [{ type: 'BUTTONS', buttons }] : []),
  ],
});
const TEMPLATES = [
  template(1, 'welcome', 'Hi there'),
  template(2, 'survey', 'How was it?', [
    { type: 'FLOW', text: 'Answer', flow_id: '1' },
  ]),
  template(3, 'contact', 'Share it', [
    { type: 'REQUEST_CONTACT_INFO', text: 'Share contact info' },
  ]),
  template(4, 'appointment', 'Your *visit* is on {{1}}'),
];
const USAGE = [
  { name: 'welcome', language: 'en', recent_count: 3, total_count: 5 },
  { name: 'survey', language: 'en', recent_count: 0, total_count: 1 },
];

describe('TemplateList', () => {
  let wrapper;
  const syncTemplates = vi.fn();
  const find = id => wrapper.find(`[data-test-id="${id}"]`);
  const names = (root = wrapper) =>
    root
      .findAll('[data-test-id="template-card"]')
      .map(card => card.attributes('title'));

  const mountList = async (props = {}, list = TEMPLATES) => {
    const store = createStore({
      modules: {
        inboxes: {
          namespaced: true,
          getters: {
            getFilteredWhatsAppTemplates: () => () => list,
            getInbox: () => () => ({ channel_type: 'Channel::Whatsapp' }),
            getUIFlags: () => ({ isFetching: false }),
          },
          actions: { syncTemplates },
        },
      },
    });
    wrapper = mount(TemplateList, {
      props: { inboxId: 1, ...props },
      attachTo: document.body,
      global: {
        plugins: [store],
      },
    });
    await flushPromises();
  };

  beforeEach(() => {
    vi.clearAllMocks();
    can.mockReturnValue(true);
    syncTemplates.mockResolvedValue();
    WhatsappTemplatesAPI.getUsage.mockResolvedValue({
      data: { payload: USAGE },
    });
  });
  afterEach(() => wrapper.unmount());

  it('shows the most used first and the others below, without repeating', async () => {
    await mountList();

    expect(WhatsappTemplatesAPI.getUsage).toHaveBeenCalledWith(1);
    expect(names(find('templates-MOST_USED'))).toEqual(['welcome', 'survey']);
    expect(names(find('templates-ALL'))).toEqual(['appointment', 'contact']);
    expect(
      wrapper.findAll('[data-test-id="template-usage"]').map(e => e.text())
    ).toEqual(['Sent 3 times in 90 days', 'Sent 1 time in total']);
  });

  it('opens in alphabetical order when the counts fail', async () => {
    WhatsappTemplatesAPI.getUsage.mockRejectedValue(new Error('timeout'));
    await mountList();

    expect(find('templates-MOST_USED').exists()).toBe(false);
    expect(names()).toEqual(['appointment', 'contact', 'survey', 'welcome']);
  });

  it('waits for the counts so the cards do not move', async () => {
    let answer;
    WhatsappTemplatesAPI.getUsage.mockReturnValue(
      new Promise(resolve => {
        answer = resolve;
      })
    );
    await mountList();
    expect(find('templates-loading').exists()).toBe(true);
    expect(names()).toEqual([]);

    answer({ data: { payload: USAGE } });
    await flushPromises();
    expect(find('templates-loading').exists()).toBe(false);
    expect(names()).toHaveLength(4);
  });

  it('filters the templates with a Flow', async () => {
    await mountList({ flowOnly: true });
    expect(names()).toEqual(['survey']);
    expect(find('template-flow-chip').exists()).toBe(true);
  });

  it('filters the templates that ask for the contact info', async () => {
    await mountList({ requestContactInfoOnly: true });
    expect(names()).toEqual(['contact']);
  });

  it('searches the text and says when there is nothing', async () => {
    await mountList();
    await find('template-search').setValue('VISIT');
    expect(names(find('templates-RESULTS'))).toEqual(['appointment']);

    await find('template-search').setValue('zzz');
    expect(find('templates-empty').text()).toContain('zzz');
  });

  it('emits the template of the card', async () => {
    await mountList();
    await wrapper.find('[title="appointment"]').trigger('click');
    expect(wrapper.emitted('select')).toEqual([[TEMPLATES[3]]]);
  });

  it('does not choose again while Enter is held', async () => {
    await mountList();
    const enter = repeat => {
      const event = new KeyboardEvent('keydown', {
        key: 'Enter',
        repeat,
        bubbles: true,
        cancelable: true,
      });
      wrapper.find('[title="welcome"]').element.dispatchEvent(event);
      return event.defaultPrevented;
    };

    expect(enter(false)).toBe(false);
    expect(enter(true)).toBe(true);
  });

  it('goes from the search to the cards with the arrow keys', async () => {
    await mountList();
    await find('template-search').trigger('keydown', { key: 'ArrowDown' });
    expect(document.activeElement.title).toBe('welcome');

    const press = key =>
      document.activeElement.dispatchEvent(
        new KeyboardEvent('keydown', { key, bubbles: true })
      );
    press('ArrowRight');
    expect(document.activeElement.title).toBe('survey');
    press('End');
    expect(document.activeElement.title).toBe('contact');
    press('Home');
    expect(document.activeElement.title).toBe('welcome');
  });

  describe('refresh', () => {
    it('asks for the templates of the inbox', async () => {
      await mountList();
      const button = find('refresh-templates');
      expect(button.attributes('aria-label')).toBeTruthy();

      await button.trigger('click');
      await flushPromises();
      expect(syncTemplates.mock.calls[0][1]).toBe(1);
      expect(useAlert).toHaveBeenCalledTimes(1);
      expect(wrapper.find('[role="alert"]').exists()).toBe(false);
    });

    it('says when it fails and keeps the list', async () => {
      syncTemplates.mockRejectedValue(new Error('502'));
      await mountList();
      await find('refresh-templates').trigger('click');
      await flushPromises();

      expect(wrapper.find('[role="alert"]').exists()).toBe(true);
      expect(names()).toHaveLength(4);
    });

    it('is hidden from who may not manage templates', async () => {
      can.mockReturnValue(false);
      await mountList({}, []);

      expect(find('refresh-templates').exists()).toBe(false);
      expect(find('templates-empty').text()).toContain('administrator');
    });
  });
});
