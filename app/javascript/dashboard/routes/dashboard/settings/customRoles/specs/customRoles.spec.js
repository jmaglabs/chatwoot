import { flushPromises, mount } from '@vue/test-utils';
import { createStore } from 'vuex';
import customRole from 'dashboard/store/modules/customRole';
import CustomRoleAPI from 'dashboard/api/customRole';
import { useAlert } from 'dashboard/composables';
import Index from '../Index.vue';

vi.mock('dashboard/api/customRole', () => ({
  default: { get: vi.fn(), create: vi.fn(), update: vi.fn(), delete: vi.fn() },
}));
vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));
vi.mock('vue-i18n', async importOriginal => ({
  ...(await importOriginal()),
  useI18n: () => ({
    t: (key, params) => (params ? `${key} ${Object.values(params)[0]}` : key),
  }),
}));
vi.mock('dashboard/modules/command-bar/composables/usePageCommands', () => ({
  usePageCommands: vi.fn(),
  recordCommands: () => [],
}));

const sales = {
  id: 3,
  name: 'Vendas',
  description: 'Time de vendas',
  permissions: ['conversation_participating_manage', 'contact_edit'],
  people_count: 2,
};
const support = {
  id: 4,
  name: 'Suporte',
  permissions: ['conversation_manage'],
  people_count: 0,
};

const slots = names => ({
  template: `<div>${names.map(name => `<slot name="${name}" />`).join('')}<slot /></div>`,
});

const mountPage = async (roles = [sales, support]) => {
  CustomRoleAPI.get.mockResolvedValue({ data: roles });
  // The settings keep the page alive.
  const page = {
    components: { Index },
    props: { open: { type: Boolean, default: true } },
    template: '<keep-alive><Index v-if="open" /></keep-alive>',
  };
  const wrapper = mount(page, {
    global: {
      plugins: [createStore({ modules: { customRole } })],
      directives: { tooltip: {} },
      stubs: {
        SettingsLayout: slots(['header', 'body']),
        BaseSettingsHeader: slots(['count', 'actions']),
        Dialog: {
          name: 'Dialog',
          props: ['title', 'description'],
          emits: ['confirm'],
          methods: { open() {}, close() {} },
          template: '<section :data-title="title"><slot /></section>',
        },
        Select: {
          name: 'Select',
          props: ['modelValue', 'options'],
          emits: ['update:modelValue'],
          template: '<i data-select />',
        },
      },
    },
  });
  await flushPromises();
  return wrapper;
};

const row = (wrapper, index) =>
  wrapper.findAll('[data-testid="custom-role"]')[index];
const run = (wrapper, index, action) =>
  row(wrapper, index).find(`[data-testid="role-${action}"]`).trigger('click');
const confirm = async (wrapper, dialog) => {
  wrapper.findAllComponents({ name: 'Dialog' })[dialog].vm.$emit('confirm');
  await flushPromises();
};
const FORM = 0;
const DELETE = 1;

describe('Funções', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    CustomRoleAPI.create.mockResolvedValue({ data: sales });
    CustomRoleAPI.update.mockResolvedValue({ data: sales });
    CustomRoleAPI.delete.mockResolvedValue({});
  });

  it('lists the fixed roles and the ones of the account', async () => {
    const wrapper = await mountPage();

    expect(wrapper.text()).toContain('CUSTOM_ROLE.FIXED.ADMINISTRATOR.NAME');
    expect(wrapper.findAll('[data-testid="custom-role"]')).toHaveLength(2);
    expect(row(wrapper, 0).text()).toContain('Vendas');
    expect(row(wrapper, 0).text()).toContain('CUSTOM_ROLE.PEOPLE 2');
  });

  it('creates a role from a template', async () => {
    const wrapper = await mountPage([]);
    await wrapper.find('button').trigger('click');
    await wrapper
      .findAll('[data-testid="role-templates"] button')[2]
      .trigger('click');
    await wrapper.find('#role-name').setValue('  Vendas  ');
    await wrapper
      .find('[data-testid="permission-contact_view"] input')
      .setValue(true);
    await confirm(wrapper, FORM);

    expect(CustomRoleAPI.create).toHaveBeenCalledWith({
      custom_role: {
        name: 'Vendas',
        description: 'CUSTOM_ROLE.TEMPLATES.OWN.DESCRIPTION',
        permissions: [
          'conversation_participating_manage',
          'conversation_reply',
          'conversation_assign',
          'conversation_update',
          'attendance_view',
          'webmail_view',
          'call_make',
          'contact_edit',
          'contact_view',
        ],
      },
    });
  });

  it('asks for a name', async () => {
    const wrapper = await mountPage([]);
    await wrapper.find('button').trigger('click');
    await confirm(wrapper, FORM);

    expect(CustomRoleAPI.create).not.toHaveBeenCalled();
    expect(wrapper.text()).toContain('CUSTOM_ROLE.FORM.NAME.ERROR');
  });

  it('edits a role, warning that people have it', async () => {
    const wrapper = await mountPage();
    await run(wrapper, 0, 'edit');

    expect(wrapper.text()).toContain('CUSTOM_ROLE.EDIT.IN_USE 2');
    expect(
      wrapper.find('[data-testid="permission-contact_export"] input').element
        .disabled
    ).toBe(true);

    await confirm(wrapper, FORM);
    expect(CustomRoleAPI.update).toHaveBeenCalledWith(3, {
      custom_role: {
        name: 'Vendas',
        description: 'Time de vendas',
        permissions: sales.permissions,
      },
    });
  });

  it('duplicates into a new role', async () => {
    const wrapper = await mountPage();
    await run(wrapper, 0, 'duplicate');
    await confirm(wrapper, FORM);

    expect(CustomRoleAPI.update).not.toHaveBeenCalled();
    expect(CustomRoleAPI.create.mock.calls[0][0].custom_role).toMatchObject({
      name: 'Vendas CUSTOM_ROLE.DUPLICATE.SUFFIX',
      permissions: sales.permissions,
    });
  });

  it('shows what the server refused', async () => {
    CustomRoleAPI.update.mockRejectedValue({
      response: { data: { message: 'Nome já está em uso' } },
    });
    const wrapper = await mountPage();
    await run(wrapper, 0, 'edit');
    await confirm(wrapper, FORM);

    expect(useAlert).toHaveBeenCalledWith('Nome já está em uso');
  });

  it('asks where the people go when it deletes a role in use', async () => {
    const wrapper = await mountPage();
    await run(wrapper, 0, 'delete');
    const select = wrapper.findComponent({ name: 'Select' });
    expect(select.props('options').map(({ value }) => value)).toEqual([
      'agent',
      4,
    ]);

    select.vm.$emit('update:modelValue', 4);
    await confirm(wrapper, DELETE);
    expect(CustomRoleAPI.delete).toHaveBeenCalledWith(3, 4);
  });

  it('shows who got the role in the meantime when the page comes back', async () => {
    const wrapper = await mountPage();
    await wrapper.setProps({ open: false });
    CustomRoleAPI.get.mockResolvedValue({
      data: [sales, { ...support, people_count: 1 }],
    });
    await wrapper.setProps({ open: true });
    await flushPromises();

    expect(row(wrapper, 1).text()).toContain('CUSTOM_ROLE.PEOPLE 1');
  });

  it('asks where the people go when someone got the role after it opened', async () => {
    const wrapper = await mountPage();
    await run(wrapper, 1, 'delete');
    CustomRoleAPI.delete.mockRejectedValueOnce(new Error('in use'));
    CustomRoleAPI.get.mockResolvedValue({
      data: [sales, { ...support, people_count: 1 }],
    });
    await confirm(wrapper, DELETE);
    expect(wrapper.findComponent({ name: 'Select' }).exists()).toBe(true);

    await confirm(wrapper, DELETE);
    expect(CustomRoleAPI.delete).toHaveBeenLastCalledWith(4, 'agent');
  });

  it('deletes a role without people right away', async () => {
    const wrapper = await mountPage();
    await run(wrapper, 1, 'delete');
    expect(wrapper.findComponent({ name: 'Select' }).exists()).toBe(false);

    await confirm(wrapper, DELETE);
    expect(CustomRoleAPI.delete).toHaveBeenCalledWith(4, undefined);
  });
});
