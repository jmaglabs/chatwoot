import { defineComponent, h, ref } from 'vue';
import { enableAutoUnmount, flushPromises, mount } from '@vue/test-utils';
import CrmChatbotsAPI from 'dashboard/api/crmChatbots';
import ChatbotsListPage from './ChatbotsListPage.vue';

const mocks = vi.hoisted(() => ({ push: vi.fn() }));

vi.mock('vue-router', async importOriginal => ({
  ...(await importOriginal()),
  useRouter: () => ({ push: mocks.push }),
}));
vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    accountId: ref(1),
    accountScopedRoute: (name, params) => ({ name, params }),
  }),
}));
vi.mock('dashboard/api/crmChatbots', () => ({
  default: { get: vi.fn(), create: vi.fn() },
}));

enableAutoUnmount(afterEach);

// The real dialog relies on <dialog>.showModal, missing in jsdom.
const DialogStub = defineComponent({
  emits: ['confirm'],
  setup(_, { emit, expose, slots }) {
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
              onClick: () => emit('confirm'),
            }),
          ])
        : null;
  },
});

const LayoutStub = defineComponent({
  setup(_, { slots }) {
    return () => h('div', [slots.actions?.(), slots.default?.()]);
  },
});

const KEY = 'CRM_CHATBOTS.TEMPLATES';

const openCreate = async () => {
  CrmChatbotsAPI.get.mockResolvedValue({ data: { payload: [] } });
  CrmChatbotsAPI.create.mockResolvedValue({ data: { payload: { id: 9 } } });
  const wrapper = mount(ChatbotsListPage, {
    global: {
      stubs: { Dialog: DialogStub, CrmPageLayout: LayoutStub, Spinner: true },
    },
  });
  await flushPromises();
  await wrapper.find('[data-test="create-chatbot"]').trigger('click');
  return wrapper;
};

const nameInput = wrapper => wrapper.find('[data-test="new-name"] input');
const pick = (wrapper, index) =>
  wrapper.findAll('[data-test="new-template"] input')[index].trigger('change');
const confirm = async wrapper => {
  await wrapper.find('[data-test="confirm"]').trigger('click');
  await flushPromises();
};

describe('New chatbot', () => {
  it('starts blank by default', async () => {
    const wrapper = await openCreate();
    expect(wrapper.findAll('[data-test="new-template"]')).toHaveLength(4);

    await nameInput(wrapper).setValue('Vendas');
    await confirm(wrapper);

    expect(CrmChatbotsAPI.create).toHaveBeenCalledWith({ name: 'Vendas' });
    expect(mocks.push).toHaveBeenCalledWith({
      name: 'crm_chatbot',
      params: { chatbotId: 9 },
    });
  });

  it('starts from a ready-made flow, named after it', async () => {
    const wrapper = await openCreate();
    await pick(wrapper, 1);
    expect(nameInput(wrapper).element.value).toBe(`${KEY}.welcome.TITLE`);

    await pick(wrapper, 2);
    expect(nameInput(wrapper).element.value).toBe(`${KEY}.collect.TITLE`);
    await confirm(wrapper);

    const sent = CrmChatbotsAPI.create.mock.calls[0][0];
    expect(sent.name).toBe(`${KEY}.collect.TITLE`);
    expect(sent.flow.start).toBe('message_1');
    expect(sent.flow.blocks.map(block => block.type)).toEqual([
      'message',
      'question',
      'question',
      'team',
    ]);
  });

  it('keeps a name the person typed', async () => {
    const wrapper = await openCreate();
    await nameInput(wrapper).setValue('Meu robô');
    await pick(wrapper, 3);

    expect(nameInput(wrapper).element.value).toBe('Meu robô');
  });
});
