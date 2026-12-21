import { flushPromises, mount } from '@vue/test-utils';
import { h, KeepAlive, ref } from 'vue';
import InboxesAPI from 'dashboard/api/inboxes';
import WhatsappTemplatesAPI from 'dashboard/api/whatsappTemplates';
import Index from '../Index.vue';

const push = vi.fn();
vi.mock('vue-router', () => ({ useRouter: () => ({ push }) }));
vi.mock('dashboard/components/widgets/BackButton.vue', () => ({
  default: { template: '<div />' },
}));
vi.mock('vue-i18n', () => ({
  useI18n: () => ({ t: key => key, locale: { value: 'pt_BR' } }),
}));
const inboxes = ref([]);
vi.mock('dashboard/composables/store', () => ({
  useStore: () => ({ dispatch: vi.fn().mockResolvedValue(true) }),
  useMapGetter: () => inboxes,
}));
vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    accountScopedRoute: (name, params, query) => ({ name, params, query }),
  }),
}));
vi.mock('dashboard/api/inboxes', () => ({
  default: { getMessageTemplates: vi.fn() },
}));
vi.mock('dashboard/api/whatsappTemplates', () => ({
  default: { deleteTemplate: vi.fn() },
}));

const inbox = (provider = 'whatsapp_cloud') => ({
  id: 1,
  name: 'Loja',
  channel_type: 'Channel::Whatsapp',
  provider,
});
const answer = status => ({
  data: {
    payload: [
      {
        id: '901',
        name: 'pedido',
        language: 'pt_BR',
        category: 'UTILITY',
        status,
        components: [{ type: 'BODY', text: 'Pedido confirmado.' }],
      },
    ],
  },
});
const slots = names => ({
  template: `<div>${names.map(name => `<slot name="${name}" />`).join('')}<slot /></div>`,
});
const FlowActionDialog = {
  name: 'FlowActionDialog',
  emits: ['confirm'],
  template: '<i data-test-id="confirm" @click="$emit(\'confirm\')" />',
  methods: { open: vi.fn(), close: vi.fn() },
};
const load = async () => {
  const wrapper = mount(
    { render: () => h(KeepAlive, null, { default: () => h(Index) }) },
    {
      global: {
        mocks: { $t: key => key },
        directives: { tooltip: {} },
        stubs: {
          SettingsLayout: slots(['header', 'body']),
          BaseSettingsHeader: slots(['tabs', 'actions']),
          SidePanel: {
            ...slots(['footer']),
            methods: { open() {}, close() {} },
          },
          ChannelIcon: true,
          FlowActionDialog,
        },
      },
    }
  );
  await flushPromises();
  return wrapper;
};
const byTest = (wrapper, id) => wrapper.find(`[data-test-id="${id}"]`);
const openCard = async wrapper => {
  await wrapper.findComponent({ name: 'TemplateCard' }).vm.$emit('preview');
  await flushPromises();
};

describe('Templates page', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    vi.useFakeTimers({ toFake: ['setInterval', 'clearInterval'] });
    inboxes.value = [inbox()];
    InboxesAPI.getMessageTemplates.mockResolvedValue(answer('APPROVED'));
  });
  afterEach(() => vi.useRealTimers());

  it('opens the new template page', async () => {
    const wrapper = await load();
    await byTest(wrapper, 'new-template').trigger('click');
    expect(push).toHaveBeenCalledWith({
      name: 'settings_templates_new',
      params: {},
      query: {},
    });
  });

  it('has no new template button without a Cloud inbox', async () => {
    inboxes.value = [inbox('default')];
    const wrapper = await load();
    expect(byTest(wrapper, 'new-template').exists()).toBe(false);
  });

  it('looks for the answer of Meta only while a template is pending', async () => {
    InboxesAPI.getMessageTemplates.mockResolvedValue(answer('PENDING'));
    const wrapper = await load();
    expect(wrapper.text()).toContain('STATUSES.PENDING');

    InboxesAPI.getMessageTemplates.mockResolvedValue(answer('APPROVED'));
    vi.advanceTimersByTime(30000);
    await flushPromises();
    expect(wrapper.text()).toContain('STATUSES.APPROVED');
    expect(InboxesAPI.getMessageTemplates).toHaveBeenCalledTimes(2);

    vi.advanceTimersByTime(90000);
    await flushPromises();
    expect(InboxesAPI.getMessageTemplates).toHaveBeenCalledTimes(2);
    wrapper.unmount();
    expect(vi.getTimerCount()).toBe(0);
  });

  it('opens the edit and the copy of a template', async () => {
    const wrapper = await load();
    await openCard(wrapper);
    await byTest(wrapper, 'template-edit').trigger('click');
    await byTest(wrapper, 'template-duplicate').trigger('click');
    expect(push.mock.calls.map(([to]) => to)).toEqual([
      {
        name: 'settings_templates_edit',
        params: { inboxId: 1, templateId: '901' },
        query: undefined,
      },
      {
        name: 'settings_templates_new',
        params: {},
        query: { inbox_id: 1, copy: '901' },
      },
    ]);
  });

  it('deletes only after the confirmation and reads the list again', async () => {
    WhatsappTemplatesAPI.deleteTemplate.mockResolvedValue({});
    const wrapper = await load();
    await openCard(wrapper);
    await byTest(wrapper, 'template-delete').trigger('click');
    await flushPromises();
    expect(FlowActionDialog.methods.open).toHaveBeenCalledTimes(1);
    expect(WhatsappTemplatesAPI.deleteTemplate).not.toHaveBeenCalled();

    await byTest(wrapper, 'confirm').trigger('click');
    await flushPromises();
    expect(WhatsappTemplatesAPI.deleteTemplate).toHaveBeenCalledWith(1, '901');
    expect(InboxesAPI.getMessageTemplates).toHaveBeenCalledTimes(2);
  });
});
