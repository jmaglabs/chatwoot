import { flushPromises, mount } from '@vue/test-utils';
import CrmContactOwnerAPI from 'dashboard/api/crmContactOwner';
import ContactOwner from './ContactOwner.vue';

const mocks = vi.hoisted(() => ({ alert: vi.fn() }));

vi.mock('dashboard/composables', () => ({ useAlert: mocks.alert }));
vi.mock('dashboard/api/crmContactOwner', () => ({
  default: { show: vi.fn(), set: vi.fn(), remove: vi.fn() },
}));

const people = [
  { id: 7, name: 'Ana Vendas' },
  { id: 8, name: 'Bia Admin' },
];
const response = (payload, canManage = true) => ({
  data: {
    payload,
    meta: { can_manage: canManage, people: canManage ? people : [] },
  },
});

const mountBlock = async (contactId = 5) => {
  const wrapper = mount(ContactOwner, {
    props: { contactId },
    global: { stubs: { Spinner: true } },
  });
  await flushPromises();
  return wrapper;
};

describe('ContactOwner', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    CrmContactOwnerAPI.show.mockResolvedValue(response(null));
  });

  it('shows the seller to agents without letting them change it', async () => {
    CrmContactOwnerAPI.show.mockResolvedValue(
      response({ user_id: 7, name: 'Ana Vendas', assigned_by: 'Bia' }, false)
    );
    const wrapper = await mountBlock();

    expect(CrmContactOwnerAPI.show).toHaveBeenCalledWith(5);
    expect(wrapper.get('[data-testid="owner-name"]').text()).toContain(
      'Ana Vendas'
    );
    expect(wrapper.find('[data-testid="owner-edit"]').exists()).toBe(false);
    expect(wrapper.find('[data-testid="owner-remove"]').exists()).toBe(false);
  });

  it('lets an admin set a seller, starting with nobody picked', async () => {
    CrmContactOwnerAPI.set.mockResolvedValue(
      response({ user_id: 8, name: 'Bia Admin', assigned_by: 'Bia Admin' })
    );
    const wrapper = await mountBlock();
    expect(wrapper.find('[data-testid="owner-none"]').exists()).toBe(true);

    await wrapper.get('[data-testid="owner-edit"]').trigger('click');
    const select = wrapper.get('[data-testid="owner-select"]');
    expect(select.element.value).toBe('');
    expect(
      wrapper.get('[data-testid="owner-save"]').attributes('disabled')
    ).toBeDefined();

    await select.setValue(8);
    await wrapper.get('[data-testid="owner-form"]').trigger('submit');
    await flushPromises();

    expect(CrmContactOwnerAPI.set).toHaveBeenCalledWith(5, 8);
    expect(wrapper.find('[data-testid="owner-form"]').exists()).toBe(false);
    expect(wrapper.get('[data-testid="owner-name"]').text()).toContain(
      'Bia Admin'
    );
  });

  it('removes the seller only after confirming', async () => {
    CrmContactOwnerAPI.show.mockResolvedValue(
      response({ user_id: 7, name: 'Ana Vendas', assigned_by: null })
    );
    CrmContactOwnerAPI.remove.mockResolvedValue({});
    const wrapper = await mountBlock();

    await wrapper.get('[data-testid="owner-remove"]').trigger('click');
    expect(CrmContactOwnerAPI.remove).not.toHaveBeenCalled();
    await wrapper.get('[data-testid="owner-confirm-remove"]').trigger('click');
    await flushPromises();

    expect(CrmContactOwnerAPI.remove).toHaveBeenCalledWith(5);
    expect(wrapper.find('[data-testid="owner-none"]').exists()).toBe(true);
  });

  it('shows the server message when saving fails', async () => {
    CrmContactOwnerAPI.set.mockRejectedValue({
      response: { data: { message: 'Escolha uma pessoa desta conta.' } },
    });
    const wrapper = await mountBlock();

    await wrapper.get('[data-testid="owner-edit"]').trigger('click');
    await wrapper.get('[data-testid="owner-select"]').setValue(7);
    await wrapper.get('[data-testid="owner-form"]').trigger('submit');
    await flushPromises();

    expect(mocks.alert).toHaveBeenCalledWith('Escolha uma pessoa desta conta.');
    expect(wrapper.find('[data-testid="owner-form"]').exists()).toBe(true);
  });

  it('offers a retry when loading fails and reloads for another contact', async () => {
    CrmContactOwnerAPI.show.mockRejectedValueOnce(new Error('down'));
    const wrapper = await mountBlock();
    expect(wrapper.get('[role="alert"]').text()).toContain(
      'CRM_CONTACT_OWNER.LOAD_ERROR'
    );

    await wrapper.setProps({ contactId: 9 });
    await flushPromises();
    expect(CrmContactOwnerAPI.show).toHaveBeenLastCalledWith(9);
    expect(wrapper.find('[role="alert"]').exists()).toBe(false);
  });
});
