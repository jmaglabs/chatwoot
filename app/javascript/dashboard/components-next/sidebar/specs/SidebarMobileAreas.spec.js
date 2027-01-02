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

const SEARCH = { search: '<a data-search>Buscar</a>' };
const ENTRIES = [
  {
    key: 'social-home',
    label: 'Início',
    icon: 'i-lucide-house',
    to: { path: '/social' },
    isActive: true,
  },
  {
    key: 'google-reviews',
    label: 'Google Business',
    icon: 'i-lucide-store',
    to: { path: '/reviews' },
    count: 4,
    isActive: false,
  },
];

const mountMenu = async (props, slots = SEARCH) => {
  const router = createRouter({
    history: createMemoryHistory(),
    routes: ['/', '/overview', '/settings', '/social', '/reviews'].map(
      path => ({ path, component: page })
    ),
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
    slots,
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

  describe('in a system without areas', () => {
    const mountSystem = slots =>
      mountMenu(
        { overview: null, settings: null, areas: [], entries: ENTRIES },
        slots
      );

    it('lists the screens of the system in a single step', async () => {
      const wrapper = await mountSystem({});

      expect(names(wrapper)).toEqual(['social-home', 'google-reviews']);
      const home = wrapper.get('[data-area="social-home"]');
      expect(home.text()).toContain('Início');
      expect(home.attributes('href')).toBe('/social');
      expect(home.attributes('aria-current')).toBe('page');
      const reviews = wrapper.get('[data-area="google-reviews"]');
      expect(reviews.text()).toContain('4');
      expect(reviews.attributes('aria-current')).toBeUndefined();
      wrapper.unmount();
    });

    it('closes when one of the screens is chosen', async () => {
      const wrapper = await mountSystem({});
      await wrapper.get('[data-area="google-reviews"]').trigger('click');
      expect(wrapper.emitted('close')).toHaveLength(1);
      wrapper.unmount();
    });

    it('has no search and no settings when the system has none', async () => {
      const wrapper = await mountSystem({});
      expect(wrapper.find('[data-search]').exists()).toBe(false);
      expect(wrapper.find('[data-area="settings"]').exists()).toBe(false);
      // The way out of the menu stays.
      expect(wrapper.find('[data-menu-close]').exists()).toBe(true);
      wrapper.unmount();
    });
  });

  it('keeps the screens of a system above the areas', async () => {
    const wrapper = await mountMenu({ entries: ENTRIES });
    expect(names(wrapper)).toEqual([
      'overview',
      'social-home',
      'google-reviews',
      'service',
      'crm',
      'settings',
    ]);
    wrapper.unmount();
  });

  it('shows the way to the other systems above the menu and closes on it', async () => {
    const wrapper = await mountMenu(
      {},
      { ...SEARCH, system: '<a data-system-switcher>Trocar de sistema</a>' }
    );
    const switcher = wrapper.get('[data-system-switcher]');
    const order = wrapper
      .findAll('[data-system-switcher], [data-search], [data-area]')
      .map(node => node.element);
    expect(order[0]).toBe(switcher.element);

    await switcher.trigger('click');
    expect(wrapper.emitted('close')).toHaveLength(1);
    wrapper.unmount();
  });

  it('leaves no empty row for a person with a single system', async () => {
    const wrapper = await mountMenu();
    expect(wrapper.find('[data-system-switcher]').exists()).toBe(false);
    expect(wrapper.get('header').element.nextElementSibling).toBe(
      wrapper.get('[data-search]').element.parentElement
    );
    wrapper.unmount();
  });
});
