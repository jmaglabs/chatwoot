import { flushPromises, mount } from '@vue/test-utils';
import CrmContactMemoriesAPI from 'dashboard/api/crmContactMemories';
import ContactAiMemory from './ContactAiMemory.vue';

const mocks = vi.hoisted(() => ({ alert: vi.fn() }));

vi.mock('dashboard/composables', () => ({ useAlert: mocks.alert }));
vi.mock('dashboard/api/crmContactMemories', () => ({
  default: { list: vi.fn(), add: vi.fn(), edit: vi.fn(), remove: vi.fn() },
}));

const memory = (overrides = {}) => ({
  id: 1,
  content: 'Prefere contato pela manhã.',
  source: 'manual',
  created_by: 'Ana',
  ...overrides,
});

const aiMemory = () =>
  memory({
    id: 9,
    content: 'Prefere áudio.',
    source: 'ai',
    kind: 'preference',
    channel: 'Channel::Whatsapp',
    created_by: null,
    updated_at: 1798632000,
  });

const mountBlock = async (contactId = 5) => {
  const wrapper = mount(ContactAiMemory, {
    props: { contactId },
    global: { stubs: { Spinner: true } },
  });
  await flushPromises();
  return wrapper;
};

const rows = wrapper => wrapper.findAll('[data-testid="memory-row"]');

describe('ContactAiMemory', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    CrmContactMemoriesAPI.list.mockResolvedValue({
      data: {
        payload: [memory()],
        meta: { max_content: 500, max_items: 30 },
      },
    });
  });

  it('lists the notes of the contact with who wrote them', async () => {
    const wrapper = await mountBlock();

    expect(CrmContactMemoriesAPI.list).toHaveBeenCalledWith(5);
    expect(rows(wrapper)).toHaveLength(1);
    expect(rows(wrapper)[0].text()).toContain('Prefere contato pela manhã.');
    expect(rows(wrapper)[0].text()).toContain('CRM_CONTACT_MEMORY.BY');
    expect(wrapper.get('[data-testid="memory-count"]').text()).toBe('1');
  });

  it('adds a note and closes the form', async () => {
    CrmContactMemoriesAPI.add.mockResolvedValue({
      data: { payload: memory({ id: 2, content: 'Cliente VIP.' }) },
    });
    const wrapper = await mountBlock();

    await wrapper.get('[data-testid="memory-add"]').trigger('click');
    const input = wrapper.get('[data-testid="memory-input"]');
    expect(input.attributes('maxlength')).toBe('500');
    await input.setValue('  Cliente VIP. ');
    await wrapper.get('[data-testid="memory-form"]').trigger('submit');
    await flushPromises();

    expect(CrmContactMemoriesAPI.add).toHaveBeenCalledWith(5, 'Cliente VIP.');
    expect(rows(wrapper)).toHaveLength(2);
    expect(wrapper.find('[data-testid="memory-form"]').exists()).toBe(false);
  });

  it('keeps the draft and shows the server message when saving fails', async () => {
    CrmContactMemoriesAPI.add.mockRejectedValue({
      response: { data: { message: 'Um contato pode ter até 30 notas.' } },
    });
    const wrapper = await mountBlock();

    await wrapper.get('[data-testid="memory-add"]').trigger('click');
    await wrapper.get('[data-testid="memory-input"]').setValue('Outra');
    await wrapper.get('[data-testid="memory-form"]').trigger('submit');
    await flushPromises();

    expect(mocks.alert).toHaveBeenCalledWith(
      'Um contato pode ter até 30 notas.'
    );
    expect(wrapper.get('[data-testid="memory-input"]').element.value).toBe(
      'Outra'
    );
  });

  it('deletes a note only after confirmation', async () => {
    CrmContactMemoriesAPI.remove.mockResolvedValue({});
    const wrapper = await mountBlock();

    await wrapper.get('[data-testid="memory-delete"]').trigger('click');
    expect(CrmContactMemoriesAPI.remove).not.toHaveBeenCalled();
    await wrapper.get('[data-testid="memory-confirm-delete"]').trigger('click');
    await flushPromises();

    expect(CrmContactMemoriesAPI.remove).toHaveBeenCalledWith(5, 1);
    expect(wrapper.find('[data-testid="memory-empty"]').exists()).toBe(true);
  });

  it('tells the notes of the AI: what about, from which channel and when', async () => {
    CrmContactMemoriesAPI.list.mockResolvedValue({
      data: { payload: [memory(), aiMemory()] },
    });
    const wrapper = await mountBlock();
    const origins = wrapper
      .findAll('[data-testid="memory-origin"]')
      .map(item => item.text());

    expect(origins[0]).toBe('CRM_CONTACT_MEMORY.BY');
    expect(origins[1]).toContain(
      'CRM_CONTACT_MEMORY.FROM_AI · CRM_CONTACT_MEMORY.KINDS.PREFERENCE · WhatsApp · '
    );
  });

  it('changes a note of the AI, telling that it becomes of the team', async () => {
    CrmContactMemoriesAPI.list.mockResolvedValue({
      data: { payload: [aiMemory()] },
    });
    CrmContactMemoriesAPI.edit.mockResolvedValue({
      data: { payload: memory({ id: 9, content: 'Prefere e-mail.' }) },
    });
    const wrapper = await mountBlock();

    await wrapper.get('[data-testid="memory-edit"]').trigger('click');
    expect(wrapper.find('[data-testid="memory-edit-hint"]').exists()).toBe(
      true
    );
    const input = wrapper.get('[data-testid="memory-input"]');
    expect(input.element.value).toBe('Prefere áudio.');
    await input.setValue('Prefere e-mail.');
    await wrapper.get('[data-testid="memory-form"]').trigger('submit');
    await flushPromises();

    expect(CrmContactMemoriesAPI.edit).toHaveBeenCalledWith(
      5,
      9,
      'Prefere e-mail.'
    );
    expect(rows(wrapper)).toHaveLength(1);
    expect(rows(wrapper)[0].text()).toContain('CRM_CONTACT_MEMORY.BY');
  });

  it('does not count the notes of the AI in the limit of the team', async () => {
    CrmContactMemoriesAPI.list.mockResolvedValue({
      data: { payload: [aiMemory()], meta: { max_content: 500, max_items: 1 } },
    });
    const wrapper = await mountBlock();

    expect(wrapper.find('[data-testid="memory-add"]').exists()).toBe(true);
  });

  it('hides the add button when the contact is full', async () => {
    CrmContactMemoriesAPI.list.mockResolvedValue({
      data: { payload: [memory()], meta: { max_content: 500, max_items: 1 } },
    });
    const wrapper = await mountBlock();

    expect(wrapper.find('[data-testid="memory-add"]').exists()).toBe(false);
  });

  it('reloads for another contact and ignores a late answer of the old one', async () => {
    let resolveOld;
    CrmContactMemoriesAPI.list.mockReturnValueOnce(
      new Promise(resolve => {
        resolveOld = resolve;
      })
    );
    const wrapper = await mountBlock(5);
    CrmContactMemoriesAPI.list.mockResolvedValueOnce({
      data: { payload: [memory({ id: 7, content: 'Do contato 6.' })] },
    });

    await wrapper.setProps({ contactId: 6 });
    await flushPromises();
    resolveOld({ data: { payload: [memory()] } });
    await flushPromises();

    expect(CrmContactMemoriesAPI.list).toHaveBeenLastCalledWith(6);
    expect(rows(wrapper)).toHaveLength(1);
    expect(rows(wrapper)[0].text()).toContain('Do contato 6.');
  });

  it('shows a retry when the notes cannot load', async () => {
    CrmContactMemoriesAPI.list.mockRejectedValueOnce(new Error('x'));
    const wrapper = await mountBlock();

    expect(wrapper.get('[role="alert"]').text()).toContain(
      'CRM_CONTACT_MEMORY.LOAD_ERROR'
    );
    await wrapper.get('[role="alert"] button').trigger('click');
    await flushPromises();
    expect(rows(wrapper)).toHaveLength(1);
  });
});
