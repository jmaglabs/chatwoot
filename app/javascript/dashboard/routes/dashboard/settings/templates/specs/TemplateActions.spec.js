import { flushPromises, mount } from '@vue/test-utils';
import WhatsappTemplatesAPI from 'dashboard/api/whatsappTemplates';
import TemplateCard from '../TemplateCard.vue';
import TemplatePreviewDrawer from '../TemplatePreviewDrawer.vue';
import TemplateDeleteDialog from '../components/TemplateDeleteDialog.vue';

vi.mock('vue-i18n', () => ({
  useI18n: () => ({
    t: (key, params) => (params?.name ? `${key}|${params.name}` : key),
    locale: { value: 'pt_BR' },
  }),
}));
const alert = vi.fn();
vi.mock('dashboard/composables', () => ({ useAlert: text => alert(text) }));
vi.mock('dashboard/api/whatsappTemplates', () => ({
  default: { deleteTemplate: vi.fn() },
}));

const MGMT = 'WHATSAPP_TEMPLATE_MGMT';
const template = (changes = {}) => ({
  id: '901',
  key: 'k',
  name: 'pedido',
  language: 'pt_BR',
  category: 'UTILITY',
  status: 'APPROVED',
  platform: 'whatsapp',
  inboxNames: 'Loja',
  inboxes: [
    {
      id: 1,
      name: 'Loja',
      channel_type: 'Channel::Whatsapp',
      provider: 'whatsapp_cloud',
    },
  ],
  components: [{ type: 'BODY', text: 'Pedido *confirmado*.' }],
  ...changes,
});
const slotStub = {
  template: '<div><slot /><slot name="footer" /></div>',
  methods: { open() {}, close() {} },
};
const global = {
  mocks: { $t: key => key },
  directives: { tooltip: {} },
  stubs: { SidePanel: slotStub, ChannelIcon: true, TemplatePreview: true },
};
const byTest = (wrapper, id) => wrapper.find(`[data-test-id="${id}"]`);

describe('TemplateCard', () => {
  it.each([
    ['APPROVED', 'APPROVED'],
    ['pending', 'PENDING'],
    ['received', 'PENDING'],
    ['PAUSED', 'PAUSED'],
  ])('shows the status %s', (status, key) => {
    const wrapper = mount(TemplateCard, {
      props: { template: template({ status }) },
      global,
    });
    expect(wrapper.text()).toContain(`${MGMT}.STATUSES.${key}`);
    expect(byTest(wrapper, 'template-rejection').exists()).toBe(false);
  });

  it.each([
    ['INCORRECT_CATEGORY', 'INCORRECT_CATEGORY'],
    ['NONE', 'UNKNOWN'],
    [undefined, 'UNKNOWN'],
  ])('explains the rejection %s', (reason, key) => {
    const wrapper = mount(TemplateCard, {
      props: {
        template: template({ status: 'REJECTED', rejected_reason: reason }),
      },
      global,
    });
    expect(byTest(wrapper, 'template-rejection').text()).toBe(
      `${MGMT}.REJECTION.${key}`
    );
  });
});

describe('TemplatePreviewDrawer', () => {
  const drawer = changes =>
    mount(TemplatePreviewDrawer, {
      props: { template: template(changes) },
      global,
    });
  const actions = wrapper =>
    ['edit', 'duplicate', 'delete'].filter(action =>
      byTest(wrapper, `template-${action}`).exists()
    );

  it('previews the template and asks the page for the actions', async () => {
    const wrapper = drawer();
    expect(byTest(wrapper, 'template-bubble-body').html()).toContain(
      'font-semibold'
    );
    expect(actions(wrapper)).toEqual(['edit', 'duplicate', 'delete']);
    expect(byTest(wrapper, 'template-actions-hint').exists()).toBe(false);

    await byTest(wrapper, 'template-delete').trigger('click');
    expect(wrapper.emitted('delete')[0][0].id).toBe('901');
  });

  it('does not edit while Meta reviews', () => {
    const wrapper = drawer({ status: 'PENDING' });
    expect(actions(wrapper)).toEqual(['duplicate', 'delete']);
    expect(byTest(wrapper, 'template-actions-hint').text()).toBe(
      `${MGMT}.ACTIONS.EDIT_LOCKED`
    );
  });

  it('only deletes a template with parts this form does not have', () => {
    const wrapper = drawer({ components: [{ type: 'CAROUSEL' }] });
    expect(actions(wrapper)).toEqual(['delete']);
    expect(byTest(wrapper, 'template-actions-hint').text()).toBe(
      `${MGMT}.ACTIONS.UNSUPPORTED`
    );
  });

  it('has no actions for other providers', () => {
    const wrapper = drawer({
      inboxes: [
        { id: 1, channel_type: 'Channel::Whatsapp', provider: 'default' },
      ],
    });
    expect(actions(wrapper)).toEqual([]);
  });
});

describe('TemplateDeleteDialog', () => {
  const FlowActionDialog = {
    name: 'FlowActionDialog',
    props: ['texts', 'isLoading'],
    emits: ['confirm'],
    template: '<button @click="$emit(\'confirm\')">{{ texts.title }}</button>',
    methods: { open() {}, close() {} },
  };
  const open = async () => {
    const wrapper = mount(TemplateDeleteDialog, {
      global: { stubs: { FlowActionDialog } },
    });
    wrapper.vm.open(template());
    await flushPromises();
    return wrapper;
  };
  beforeEach(() => vi.clearAllMocks());

  it('deletes only after the confirmation', async () => {
    WhatsappTemplatesAPI.deleteTemplate.mockResolvedValue({});
    const wrapper = await open();
    expect(wrapper.text()).toBe(`${MGMT}.DELETE.TITLE|pedido`);
    expect(WhatsappTemplatesAPI.deleteTemplate).not.toHaveBeenCalled();

    await wrapper.find('button').trigger('click');
    await flushPromises();
    expect(WhatsappTemplatesAPI.deleteTemplate).toHaveBeenCalledWith(1, '901');
    expect(wrapper.emitted('deleted')).toHaveLength(1);
  });

  it('shows why Meta refused', async () => {
    WhatsappTemplatesAPI.deleteTemplate.mockRejectedValue({
      response: { data: { error: 'A Meta recusou' } },
    });
    const wrapper = await open();
    await wrapper.find('button').trigger('click');
    await flushPromises();
    expect(alert).toHaveBeenCalledWith('A Meta recusou');
    expect(wrapper.emitted('deleted')).toBeUndefined();
  });
});
