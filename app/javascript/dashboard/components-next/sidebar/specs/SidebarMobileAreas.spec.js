import { flushPromises, mount } from '@vue/test-utils';
import { createMemoryHistory, createRouter } from 'vue-router';
import SidebarMobileAreas from '../SidebarMobileAreas.vue';

const page = { template: '<i />' };
const AREAS = [
  {
    name: 'service',
    label: 'Atendimento',
    icon: 'i-lucide-headset',
    count: 12,
    items: [{ name: 'Calls', label: 'Ligações' }],
  },
  {
    name: 'crm',
    label: 'CRM',
    icon: 'i-lucide-handshake',
    count: 0,
    items: [{ name: 'Reminders', label: 'Lembretes' }],
  },
];
const PanelStub = {
  name: 'SidebarAreaPanel',
  props: ['label', 'items', 'hideTitle'],
  emits: ['choose'],
  template: `<ul><li v-for="item in items" :key="item.name" data-screen>{{ item.label }}</li></ul>`,
};

const mountMenu = async props => {
  const router = createRouter({
    history: createMemoryHistory(),
    routes: ['/', '/overview', '/settings'].map(path => ({
      path,
      component: page,
    })),
  });
  await router.push('/');
  return mount(SidebarMobileAreas, {
    props: {
      isOpen: true,
      areas: AREAS,
      activeArea: 'crm',
      overview: {
        label: 'Visão geral',
        icon: 'i-lucide-inbox',
        to: { path: '/overview' },
        count: 3,
        isActive: false,
      },
      settings: {
        label: 'Configurações',
        icon: 'i-lucide-settings',
        to: { path: '/settings' },
        isActive: false,
      },
      ...props,
    },
    slots: { search: '<a data-search>Buscar</a>' },
    global: {
      plugins: [router],
      stubs: { Icon: true, SidebarAreaPanel: PanelStub },
    },
    attachTo: document.body,
  });
};
const names = wrapper =>
  wrapper.findAll('[data-area]').map(area => area.attributes('data-area'));

describe('SidebarMobileAreas', () => {
  it('starts with the areas, the overview first and the settings in the footer', async () => {
    const wrapper = await mountMenu();
    expect(names(wrapper)).toEqual(['overview', 'service', 'crm', 'settings']);
    expect(wrapper.get('[data-area="service"]').text()).toContain('12');
    expect(wrapper.find('[data-screen]').exists()).toBe(false);
    expect(wrapper.find('footer [data-area="settings"]').exists()).toBe(true);
    wrapper.unmount();
  });

  it('keeps what needs a decision right below the overview', async () => {
    const wrapper = await mountMenu({
      needsYou: {
        label: 'Precisa de você',
        icon: 'i-lucide-list-checks',
        to: { path: '/overview' },
        isActive: false,
      },
    });
    expect(names(wrapper).slice(0, 2)).toEqual(['overview', 'needs-you']);
    expect(wrapper.get('[data-area="needs-you"]').text()).toContain(
      'Precisa de você'
    );
    wrapper.unmount();
  });

  it('shows the screens of the area tapped, and goes back to the areas', async () => {
    const wrapper = await mountMenu();
    await wrapper.get('[data-area="service"]').trigger('click');
    await flushPromises();
    expect(wrapper.get('[data-screen]').text()).toBe('Ligações');
    expect(names(wrapper)).toEqual(['settings']);
    const back = wrapper.get('[data-areas-back]');
    expect(back.text()).toBe('Atendimento');
    expect(document.activeElement).toBe(back.element);
    // Opening an area is not choosing a screen: the menu stays.
    expect(wrapper.emitted('close')).toBeUndefined();

    await back.trigger('click');
    await flushPromises();
    expect(names(wrapper)).toContain('crm');
    expect(document.activeElement).toBe(
      wrapper.get('[data-area="service"]').element
    );
    wrapper.unmount();
  });

  it('closes when a screen is chosen and opens again on the areas', async () => {
    const wrapper = await mountMenu();
    await wrapper.get('[data-area="crm"]').trigger('click');
    wrapper.getComponent(PanelStub).vm.$emit('choose');
    expect(wrapper.emitted('close')).toHaveLength(1);
    await wrapper.setProps({ isOpen: false });
    await wrapper.setProps({ isOpen: true });
    expect(names(wrapper)).toContain('service');
    wrapper.unmount();
  });

  it.each([
    ['the overview', '[data-area="overview"]'],
    ['the settings', '[data-area="settings"]'],
    ['the search', '[data-search]'],
    ['the close button', '[data-menu-close]'],
  ])('closes on %s', async (_, selector) => {
    const wrapper = await mountMenu();
    await wrapper.get(selector).trigger('click');
    expect(wrapper.emitted('close')).toHaveLength(1);
    wrapper.unmount();
  });

  it('has no overview for who may not open it', async () => {
    const wrapper = await mountMenu({ overview: null });
    expect(names(wrapper)[0]).toBe('service');
    wrapper.unmount();
  });
});
