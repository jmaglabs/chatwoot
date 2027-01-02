import { flushPromises, mount } from '@vue/test-utils';
import { createStore } from 'vuex';
import EditAgent from '../EditAgent.vue';

vi.mock('dashboard/composables', async importOriginal => ({
  ...(await importOriginal()),
  useAlert: vi.fn(),
}));
vi.mock('dashboard/api/auth', () => ({
  default: { resetPassword: vi.fn() },
}));

let store;
const mountForm = (props = {}) => {
  store = createStore({
    getters: {
      'agents/getUIFlags': () => ({ isUpdating: false }),
      'customRole/getCustomRoles': () => [],
    },
  });
  vi.spyOn(store, 'dispatch').mockResolvedValue();
  return mount(EditAgent, {
    props: {
      id: 5,
      name: 'Ana Teste',
      email: 'ana@example.com',
      type: 'agent',
      availability: 'online',
      ...props,
    },
    global: {
      plugins: [store],
      stubs: { RouterLink: { template: '<a><slot /></a>' } },
    },
  });
};

const box = (wrapper, name) =>
  wrapper.get(`[data-agent-system="${name}"] input`);
const checked = wrapper =>
  ['chat', 'social'].filter(name => box(wrapper, name).element.checked);
const submit = async wrapper => {
  await wrapper.get('form').trigger('submit');
  await flushPromises();
};
const roleSelect = wrapper => wrapper.findAll('select')[0];

describe('EditAgent', () => {
  it('starts from the systems the person has today', () => {
    expect(checked(mountForm({ systems: ['social'] }))).toEqual(['social']);
    expect(checked(mountForm({ systems: ['chat', 'social'] }))).toEqual([
      'chat',
      'social',
    ]);
  });

  it('counts a person without the list as having every system', () => {
    expect(checked(mountForm())).toEqual(['chat', 'social']);
    expect(checked(mountForm({ systems: [] }))).toEqual(['chat', 'social']);
  });

  it('saves the systems with the rest of the person', async () => {
    const wrapper = mountForm({ systems: ['chat', 'social'] });
    await box(wrapper, 'chat').setValue(false);
    await submit(wrapper);

    expect(store.dispatch).toHaveBeenCalledWith('agents/update', {
      id: 5,
      name: 'Ana Teste',
      availability: 'online',
      role: 'agent',
      custom_role_id: null,
      systems: ['social'],
    });
    expect(wrapper.emitted('close')).toHaveLength(1);
  });

  it('keeps the systems of a person when something else changes', async () => {
    const wrapper = mountForm({ systems: ['social'] });
    await wrapper.get('input[type="text"]').setValue('Ana Maria');
    await submit(wrapper);

    expect(store.dispatch).toHaveBeenCalledWith(
      'agents/update',
      expect.objectContaining({ name: 'Ana Maria', systems: ['social'] })
    );
  });

  it('leaves the systems of an administrator to the server', async () => {
    const wrapper = mountForm({
      type: 'administrator',
      systems: ['chat', 'social'],
    });

    expect(box(wrapper, 'social').element.disabled).toBe(true);
    await submit(wrapper);

    expect(store.dispatch).toHaveBeenCalledWith('agents/update', {
      id: 5,
      name: 'Ana Teste',
      availability: 'online',
      role: 'administrator',
      custom_role_id: null,
    });
  });

  it('lets the systems be chosen when an administrator becomes an agent', async () => {
    const wrapper = mountForm({
      type: 'administrator',
      systems: ['chat', 'social'],
    });
    await roleSelect(wrapper).setValue('agent');

    expect(box(wrapper, 'social').element.disabled).toBe(false);
    await box(wrapper, 'social').setValue(false);
    await submit(wrapper);

    expect(store.dispatch).toHaveBeenCalledWith(
      'agents/update',
      expect.objectContaining({ role: 'agent', systems: ['chat'] })
    );
  });

  it('does not save a person with no system', async () => {
    const wrapper = mountForm({ systems: ['social'] });
    await box(wrapper, 'social').setValue(false);

    expect(wrapper.find('[data-agent-systems-error]').exists()).toBe(true);
    expect(wrapper.get('button[type="submit"]').element.disabled).toBe(true);

    await submit(wrapper);

    expect(store.dispatch).not.toHaveBeenCalled();
  });
});
