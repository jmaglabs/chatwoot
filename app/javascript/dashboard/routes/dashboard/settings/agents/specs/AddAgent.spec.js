import { flushPromises, mount } from '@vue/test-utils';
import { createStore } from 'vuex';
import { useAlert } from 'dashboard/composables';
import AddAgent from '../AddAgent.vue';

vi.mock('dashboard/composables', async importOriginal => ({
  ...(await importOriginal()),
  useAlert: vi.fn(),
}));

let store;
const mountForm = ({ customRoles = [] } = {}) => {
  store = createStore({
    getters: {
      'agents/getUIFlags': () => ({ isCreating: false }),
      'customRole/getCustomRoles': () => customRoles,
    },
  });
  vi.spyOn(store, 'dispatch').mockResolvedValue();
  return mount(AddAgent, {
    global: {
      plugins: [store],
      stubs: { RouterLink: { template: '<a><slot /></a>' } },
    },
  });
};

const fill = async wrapper => {
  await wrapper.get('input[type="text"]').setValue('Ana Teste');
  await wrapper.get('input[type="email"]').setValue('ana@example.com');
};
const box = (wrapper, name) =>
  wrapper.get(`[data-agent-system="${name}"] input`);
const submit = async wrapper => {
  await wrapper.get('form').trigger('submit');
  await flushPromises();
};

describe('AddAgent', () => {
  it('invites a person with every system by default', async () => {
    const wrapper = mountForm();
    await fill(wrapper);
    await submit(wrapper);

    expect(store.dispatch).toHaveBeenCalledWith('agents/create', {
      name: 'Ana Teste',
      email: 'ana@example.com',
      role: 'agent',
      systems: ['chat', 'social'],
    });
    expect(wrapper.emitted('close')).toHaveLength(1);
    expect(useAlert).toHaveBeenCalledWith('AGENT_MGMT.ADD.API.SUCCESS_MESSAGE');
  });

  it('invites a person only for the social media', async () => {
    const wrapper = mountForm();
    await fill(wrapper);
    await box(wrapper, 'chat').setValue(false);
    await submit(wrapper);

    expect(store.dispatch).toHaveBeenCalledWith(
      'agents/create',
      expect.objectContaining({ role: 'agent', systems: ['social'] })
    );
  });

  it('sends the systems along with a role of the account', async () => {
    const wrapper = mountForm({ customRoles: [{ id: 12, name: 'Vendas' }] });
    await fill(wrapper);
    await wrapper.get('select').setValue(12);
    await box(wrapper, 'social').setValue(false);
    await submit(wrapper);

    expect(store.dispatch).toHaveBeenCalledWith('agents/create', {
      name: 'Ana Teste',
      email: 'ana@example.com',
      role: 'agent',
      custom_role_id: 12,
      systems: ['chat'],
    });
  });

  it('leaves the systems of an administrator to the server', async () => {
    const wrapper = mountForm();
    await fill(wrapper);
    await box(wrapper, 'chat').setValue(false);
    await wrapper.get('select').setValue('administrator');

    expect(box(wrapper, 'chat').element.checked).toBe(true);
    expect(box(wrapper, 'chat').element.disabled).toBe(true);

    await submit(wrapper);

    expect(store.dispatch).toHaveBeenCalledWith('agents/create', {
      name: 'Ana Teste',
      email: 'ana@example.com',
      role: 'administrator',
    });
  });

  it('does not invite a person with no system', async () => {
    const wrapper = mountForm();
    await fill(wrapper);
    await box(wrapper, 'chat').setValue(false);
    await box(wrapper, 'social').setValue(false);

    expect(wrapper.get('[data-agent-systems-error]').text()).toBe(
      'ACCOUNT_SYSTEMS.AGENT_FORM.REQUIRED'
    );
    expect(wrapper.get('button[type="submit"]').element.disabled).toBe(true);

    await submit(wrapper);

    expect(store.dispatch).not.toHaveBeenCalled();
    expect(wrapper.emitted('close')).toBeUndefined();
  });
});
