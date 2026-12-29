import { enableAutoUnmount, flushPromises, mount } from '@vue/test-utils';
import { arrangeSections } from 'dashboard/helper/sidebarLayout';
import SidebarOrganizer from '../SidebarOrganizer.vue';

const SECTIONS = [
  {
    name: 'service',
    label: 'Atendimento',
    items: [
      { name: 'Chats', label: 'Conversas', icon: 'i-lucide-inbox' },
      { name: 'Calls', label: 'Ligações', icon: 'i-lucide-phone' },
    ],
  },
  { name: 'crm', label: 'CRM', items: [{ name: 'Funnels', label: 'Funis' }] },
];

const DialogStub = {
  props: ['title'],
  emits: ['confirm'],
  methods: { open() {}, close() {} },
  template: '<div><slot /></div>',
};
const DraggableStub = {
  props: ['modelValue'],
  emits: ['update:modelValue'],
  template:
    '<ul><template v-for="(element, index) in modelValue" :key="element.name"><slot name="item" :element="element" :index="index" /></template></ul>',
};

const mountOrganizer = async (layout, { hasSavedLayout = !!layout } = {}) => {
  const wrapper = mount(SidebarOrganizer, {
    attachTo: document.body,
    props: {
      sections: arrangeSections(SECTIONS, layout),
      defaultSections: arrangeSections(SECTIONS),
      hasSavedLayout,
    },
    global: {
      stubs: { Dialog: DialogStub, Draggable: DraggableStub },
      mocks: {
        $t: (key, params = {}) =>
          [key.split('.').pop(), ...Object.values(params)].join(' '),
      },
    },
  });
  wrapper.vm.open();
  await wrapper.vm.$nextTick();
  return wrapper;
};
const press = (wrapper, label) =>
  wrapper.get(`button[aria-label="${label}"]`).trigger('click');
const saved = async wrapper => {
  await wrapper.getComponent(DialogStub).vm.$emit('confirm');
  return wrapper.emitted('save').at(-1)[0];
};
const restoreButton = wrapper =>
  wrapper.findAll('button').find(button => button.text() === 'RESTORE');

enableAutoUnmount(afterEach);

describe('SidebarOrganizer', () => {
  it('moves groups and screens with the arrows', async () => {
    const wrapper = await mountOrganizer();
    await press(wrapper, 'MOVE_DOWN Atendimento');
    await wrapper
      .get('[data-organize-section="service"] button[aria-expanded]')
      .trigger('click');
    await press(wrapper, 'MOVE_UP Ligações');
    const { sections, isDefault } = await saved(wrapper);
    expect(sections.map(({ name }) => name)).toEqual(['crm', 'service']);
    expect(sections[1].items.map(({ name }) => name)).toEqual([
      'Calls',
      'Chats',
    ]);
    expect(isDefault).toBe(false);
  });

  it('stops the arrows at the ends', async () => {
    const wrapper = await mountOrganizer();
    const disabled = label =>
      wrapper.get(`button[aria-label="${label}"]`).element.disabled;
    expect(disabled('MOVE_UP Atendimento')).toBe(true);
    expect(disabled('MOVE_DOWN Atendimento')).toBe(false);
    expect(disabled('MOVE_DOWN CRM')).toBe(true);
  });

  it('hides and shows again', async () => {
    const wrapper = await mountOrganizer();
    await press(wrapper, 'HIDE CRM');
    expect((await saved(wrapper)).sections[1].isShown).toBe(false);
    await press(wrapper, 'SHOW CRM');
    expect((await saved(wrapper)).isDefault).toBe(true);
  });

  it('restores the default only on save, and never changes the menu before', async () => {
    const wrapper = await mountOrganizer({
      sections: ['crm', 'service'],
      hidden_items: ['Calls'],
    });
    expect(restoreButton(wrapper).element.disabled).toBe(false);
    await restoreButton(wrapper).trigger('click');
    expect(restoreButton(wrapper).element.disabled).toBe(true);
    expect(wrapper.emitted('save')).toBeUndefined();
    expect(wrapper.props('sections')[0].name).toBe('crm');
    expect(await saved(wrapper)).toMatchObject({
      isDefault: true,
      isRestored: true,
    });
  });

  it('restores an order saved for screens this account does not have', async () => {
    const wrapper = await mountOrganizer(undefined, { hasSavedLayout: true });
    expect(await saved(wrapper)).toMatchObject({
      isDefault: true,
      isRestored: false,
    });
    expect(restoreButton(wrapper).element.disabled).toBe(false);
    await restoreButton(wrapper).trigger('click');
    expect(restoreButton(wrapper).element.disabled).toBe(true);
    expect((await saved(wrapper)).isRestored).toBe(true);
    wrapper.vm.open();
    expect((await saved(wrapper)).isRestored).toBe(false);
  });

  it('has nothing to restore when nothing was saved', async () => {
    const wrapper = await mountOrganizer();
    expect(restoreButton(wrapper).element.disabled).toBe(true);
  });

  it('keeps the keyboard on the line when its arrow turns off', async () => {
    const wrapper = await mountOrganizer();
    const focused = () => document.activeElement.getAttribute('aria-label');
    await press(wrapper, 'MOVE_DOWN Atendimento');
    await flushPromises();
    expect(focused()).toBe('MOVE_UP Atendimento');
    await press(wrapper, 'MOVE_UP Atendimento');
    await flushPromises();
    expect(focused()).toBe('MOVE_DOWN Atendimento');
  });

  it('says that a group is hidden instead of counting its screens', async () => {
    const wrapper = await mountOrganizer();
    const service = wrapper.get('[data-organize-section="service"]');
    expect(service.text()).toContain('SHOWN 2 2');
    await press(wrapper, 'HIDE Atendimento');
    expect(service.text()).toContain('GROUP_HIDDEN');
    expect(service.text()).not.toContain('SHOWN');
  });

  it('starts again from the saved menu each time it opens', async () => {
    const wrapper = await mountOrganizer();
    await press(wrapper, 'HIDE CRM');
    wrapper.vm.open();
    await wrapper.vm.$nextTick();
    expect((await saved(wrapper)).isDefault).toBe(true);
  });
});
