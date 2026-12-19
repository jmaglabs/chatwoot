import { defineComponent, h, ref } from 'vue';
import { enableAutoUnmount, flushPromises, mount } from '@vue/test-utils';
import CrmFollowupsAPI from 'dashboard/api/crmFollowups';
import CrmFunnelsAPI from 'dashboard/api/crmFunnels';
import { useAlert } from 'dashboard/composables';
import TemplatesDialog from './TemplatesDialog.vue';

vi.mock('dashboard/api/crmFollowups', () => ({
  default: { getTemplates: vi.fn(), createFromTemplate: vi.fn() },
}));
vi.mock('dashboard/api/crmFunnels', () => ({ default: { get: vi.fn() } }));
vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));

enableAutoUnmount(afterEach);

// The real dialog relies on <dialog>.showModal, missing in jsdom.
const DialogStub = defineComponent({
  props: { disableConfirmButton: { type: Boolean, default: false } },
  emits: ['confirm'],
  setup(props, { emit, expose, slots }) {
    const isOpen = ref(false);
    expose({
      open: () => {
        isOpen.value = true;
      },
      close: () => {
        isOpen.value = false;
      },
    });
    return () =>
      isOpen.value
        ? h('div', { 'data-test': 'dialog' }, [
            slots.default?.(),
            h('button', {
              'data-test': 'confirm',
              disabled: props.disableConfirmButton,
              onClick: () => emit('confirm'),
            }),
          ])
        : null;
  },
});

const TEMPLATES = [
  {
    id: 'quiet_customer',
    name: 'Cliente parou de responder',
    description: 'Duas mensagens no mesmo dia',
    trigger_type: 'silence',
    messages_count: 2,
    duration: 54000,
    beyond_a_day: false,
  },
  {
    id: 'quote_sent',
    name: 'Orçamento enviado',
    description: 'Três lembretes',
    trigger_type: 'stage_entered',
    messages_count: 3,
    duration: 590400,
    beyond_a_day: true,
  },
];
const FUNNELS = [
  { id: 1, name: 'Vendas', stages: [{ id: 10, name: 'Orçamento' }] },
  { id: 2, name: 'Pós-venda', stages: [{ id: 20, name: 'Retorno' }] },
];

const openDialog = async (funnels = FUNNELS) => {
  CrmFunnelsAPI.get.mockResolvedValue({ data: { payload: funnels } });
  const wrapper = mount(TemplatesDialog, {
    global: { stubs: { Dialog: DialogStub } },
  });
  wrapper.vm.open();
  await flushPromises();
  return wrapper;
};

const pick = (wrapper, index) =>
  wrapper.findAll('input[type="radio"]')[index].setValue();
const confirmButton = wrapper => wrapper.find('[data-test="confirm"]');
const select = (wrapper, field) =>
  wrapper
    .findAllComponents({ name: 'Select' })
    .find(item => item.attributes('data-field') === field);

describe('TemplatesDialog', () => {
  beforeEach(() => {
    CrmFollowupsAPI.getTemplates.mockResolvedValue({
      data: { payload: TEMPLATES },
    });
  });
  afterEach(() => vi.clearAllMocks());

  it('creates a flow from the chosen template and hands it to the page', async () => {
    CrmFollowupsAPI.createFromTemplate.mockResolvedValue({ data: { id: 9 } });
    const wrapper = await openDialog();

    expect(wrapper.findAll('[data-test="template"]')).toHaveLength(2);
    expect(confirmButton(wrapper).attributes('disabled')).toBeDefined();

    await pick(wrapper, 0);
    expect(wrapper.find('[data-test="window-hint"]').exists()).toBe(false);
    await confirmButton(wrapper).trigger('click');
    await flushPromises();

    expect(CrmFollowupsAPI.createFromTemplate).toHaveBeenCalledWith({
      template_id: 'quiet_customer',
    });
    expect(wrapper.emitted('created')).toEqual([[{ id: 9 }]]);
    expect(wrapper.find('[data-test="dialog"]').exists()).toBe(false);
  });

  it('asks for the stage when the template starts by stage', async () => {
    CrmFollowupsAPI.createFromTemplate.mockResolvedValue({ data: { id: 9 } });
    const wrapper = await openDialog();

    await pick(wrapper, 1);
    expect(wrapper.find('[data-test="window-hint"]').exists()).toBe(true);
    expect(confirmButton(wrapper).attributes('disabled')).toBeDefined();

    select(wrapper, 'template-funnel').vm.$emit('update:modelValue', 2);
    await flushPromises();
    expect(select(wrapper, 'template-stage').props('options')).toEqual([
      { value: 20, label: 'Retorno' },
    ]);
    select(wrapper, 'template-stage').vm.$emit('update:modelValue', 20);
    await flushPromises();
    await confirmButton(wrapper).trigger('click');

    expect(CrmFollowupsAPI.createFromTemplate).toHaveBeenCalledWith({
      template_id: 'quote_sent',
      funnel_id: 2,
      stage_id: 20,
    });
  });

  it('picks the only funnel and says when there is none', async () => {
    let wrapper = await openDialog([FUNNELS[0]]);
    await pick(wrapper, 1);
    expect(select(wrapper, 'template-funnel').props('modelValue')).toBe(1);

    wrapper = await openDialog([]);
    await pick(wrapper, 1);
    expect(wrapper.find('[data-test="no-funnels"]').exists()).toBe(true);
    expect(confirmButton(wrapper).attributes('disabled')).toBeDefined();
  });

  it('stays open with the server message when creating fails', async () => {
    CrmFollowupsAPI.createFromTemplate.mockRejectedValue({
      response: { data: { message: 'Escolha a etapa' } },
    });
    const wrapper = await openDialog();
    await pick(wrapper, 0);
    await confirmButton(wrapper).trigger('click');
    await flushPromises();

    expect(useAlert).toHaveBeenCalledWith('Escolha a etapa');
    expect(wrapper.find('[data-test="dialog"]').exists()).toBe(true);
    expect(wrapper.emitted('created')).toBeUndefined();
  });

  it('offers to try again when loading fails', async () => {
    CrmFollowupsAPI.getTemplates.mockRejectedValueOnce(new Error('offline'));
    const wrapper = await openDialog();
    expect(wrapper.find('[role="alert"]').text()).toBe(
      'CRM_FOLLOWUPS.TEMPLATES.LOAD_ERROR'
    );

    await wrapper
      .findAll('button')
      .find(button => button.text() === 'CRM_FOLLOWUPS.RETRY')
      .trigger('click');
    await flushPromises();
    expect(wrapper.findAll('[data-test="template"]')).toHaveLength(2);
  });
});
