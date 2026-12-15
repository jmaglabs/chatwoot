import { flushPromises, mount, RouterLinkStub } from '@vue/test-utils';
import { ref } from 'vue';
import { useAlert } from 'dashboard/composables';
import { withFullI18n } from 'test-i18n';
import KanbanBoard from './KanbanBoard.vue';
import {
  createStageDefinition,
  getStageDefinition,
  getStageConversations,
  moveConversation,
} from './kanbanApi';

const accountId = ref(1);
const isAdmin = ref(true);

vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    accountId,
    accountScopedRoute: (name, params = {}) => ({
      name,
      params: { accountId: accountId.value, ...params },
    }),
  }),
}));
vi.mock('dashboard/composables/useAdmin', () => ({
  useAdmin: () => ({ isAdmin }),
}));
vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));
vi.mock('./kanbanApi', async importOriginal => ({
  ...(await importOriginal()),
  getStageDefinition: vi.fn(),
  getStageConversations: vi.fn(),
  createStageDefinition: vi.fn(),
  moveConversation: vi.fn(),
}));

withFullI18n();

const definition = {
  attribute_display_type: 'list',
  attribute_values: ['New lead', 'Proposal sent'],
};
const conversation = { id: 23, meta: { sender: { name: 'Cliente teste' } } };

function renderBoard() {
  return mount(KanbanBoard, {
    global: {
      stubs: { RouterLink: RouterLinkStub },
    },
  });
}

describe('Sales board', () => {
  beforeEach(() => {
    accountId.value = 1;
    isAdmin.value = true;
    getStageDefinition.mockResolvedValue(definition);
    getStageConversations.mockImplementation(async stage => ({
      conversations: stage === 'New lead' ? [conversation] : [],
      count: stage === 'New lead' ? 1 : 0,
    }));
  });

  it('links a card to its conversation and moves it to the selected stage', async () => {
    moveConversation.mockImplementation(async () => {
      getStageConversations.mockImplementation(async stage => ({
        conversations: stage === 'Proposal sent' ? [conversation] : [],
        count: stage === 'Proposal sent' ? 1 : 0,
      }));
    });
    const wrapper = renderBoard();
    await flushPromises();
    const newLead = wrapper.get('section[aria-label="New lead"]');
    const proposal = wrapper.get('section[aria-label="Proposal sent"]');

    expect(newLead.findComponent(RouterLinkStub).props('to')).toEqual({
      name: 'inbox_conversation',
      params: { accountId: 1, conversation_id: 23 },
    });
    await newLead.get('select').setValue('Proposal sent');
    await flushPromises();

    expect(moveConversation).toHaveBeenCalledWith(23, 'Proposal sent');
    expect(newLead.text()).not.toContain('Cliente teste');
    expect(proposal.text()).toContain('Cliente teste');
    wrapper.unmount();
  });

  it('preserves the card position when saving fails', async () => {
    moveConversation.mockRejectedValue(new Error('Unavailable'));
    const wrapper = renderBoard();
    await flushPromises();
    const newLead = wrapper.get('section[aria-label="New lead"]');
    await newLead.get('select').setValue('Proposal sent');
    await flushPromises();

    expect(useAlert).toHaveBeenCalledWith('Could not move this conversation.');
    expect(newLead.text()).toContain('Cliente teste');
    expect(newLead.get('select').element.value).toBe('');
    wrapper.unmount();
  });

  it('moves a dragged card by dropping it in another column', async () => {
    moveConversation.mockResolvedValue();
    const wrapper = renderBoard();
    await flushPromises();
    const source = wrapper.get('section[aria-label="New lead"]');
    const target = wrapper.get('section[aria-label="Proposal sent"]');
    const dataTransfer = { setData: vi.fn(), effectAllowed: '' };

    await source.get('article').trigger('dragstart', { dataTransfer });
    await target.trigger('drop', { dataTransfer });
    await flushPromises();

    expect(dataTransfer.effectAllowed).toBe('move');
    expect(moveConversation).toHaveBeenCalledWith(23, 'Proposal sent');
    wrapper.unmount();
  });

  it('loads the next page within one column', async () => {
    getStageConversations.mockImplementation(async (stage, page) => ({
      conversations:
        stage === 'New lead'
          ? [
              page === 1
                ? conversation
                : { id: 24, meta: { sender: { name: 'Outro cliente' } } },
            ]
          : [],
      count: stage === 'New lead' ? 2 : 0,
    }));
    const wrapper = renderBoard();
    await flushPromises();
    const column = wrapper.get('section[aria-label="New lead"]');
    await column.get('button').trigger('click');
    await flushPromises();

    expect(getStageConversations).toHaveBeenCalledWith(
      'New lead',
      2,
      expect.objectContaining({ signal: expect.any(AbortSignal) })
    );
    expect(column.findAll('article')).toHaveLength(2);
    expect(column.text()).toContain('Outro cliente');
    wrapper.unmount();
  });

  it('lets an administrator configure the stages before displaying the board', async () => {
    getStageDefinition.mockResolvedValueOnce(undefined);
    createStageDefinition.mockResolvedValue(definition);
    const wrapper = renderBoard();
    await flushPromises();
    expect(getStageConversations).not.toHaveBeenCalled();
    await wrapper.get('button').trigger('click');
    await flushPromises();

    expect(createStageDefinition).toHaveBeenCalledWith(
      expect.objectContaining({
        stages: ['New lead', 'In progress', 'Proposal sent', 'Won'],
      })
    );
    expect(wrapper.get('section[aria-label="Proposal sent"]').exists()).toBe(
      true
    );
    wrapper.unmount();
  });

  it('shows standard agents that an administrator must configure the board', async () => {
    isAdmin.value = false;
    getStageDefinition.mockResolvedValueOnce(undefined);
    const wrapper = renderBoard();
    await flushPromises();

    expect(wrapper.text()).toContain('An administrator needs to set up');
    expect(wrapper.find('button').exists()).toBe(false);
    wrapper.unmount();
  });
});
