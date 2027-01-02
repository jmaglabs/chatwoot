import { mount } from '@vue/test-utils';
import { createMemoryHistory, createRouter } from 'vue-router';
import SidebarAreaRail from '../SidebarAreaRail.vue';

const page = { template: '<i />' };
const AREAS = [
  {
    name: 'service',
    label: 'Atendimento',
    icon: 'i-lucide-headset',
    to: { path: '/service' },
    count: 12,
  },
  {
    name: 'crm',
    label: 'CRM',
    icon: 'i-lucide-handshake',
    to: { path: '/crm' },
    count: 0,
  },
];
const OVERVIEW = {
  label: 'Visão geral',
  icon: 'i-lucide-inbox',
  to: { path: '/overview' },
  count: 3,
  isActive: false,
};
const SETTINGS = {
  label: 'Configurações',
  icon: 'i-lucide-settings',
  to: { path: '/settings' },
  isActive: false,
};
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

const mountRail = async (props, slots = {}) => {
  const router = createRouter({
    history: createMemoryHistory(),
    routes: [
      '/',
      '/overview',
      '/settings',
      '/service',
      '/crm',
      '/social',
      '/reviews',
    ].map(path => ({ path, component: page })),
  });
  await router.push('/');
  return mount(SidebarAreaRail, {
    props: {
      label: 'Áreas',
      areas: AREAS,
      activeArea: 'crm',
      overview: OVERVIEW,
      settings: SETTINGS,
      ...props,
    },
    slots,
    global: { plugins: [router], stubs: { Icon: true } },
  });
};
const names = wrapper =>
  wrapper
    .findAll('[data-rail-item]')
    .map(item => item.attributes('data-rail-item'));
const link = (wrapper, name) => wrapper.get(`[data-rail-item="${name}"] a`);

describe('SidebarAreaRail', () => {
  it('has the overview, one place per area and the settings at the bottom', async () => {
    const wrapper = await mountRail();

    expect(names(wrapper)).toEqual(['overview', 'service', 'crm', 'settings']);
    expect(wrapper.get('nav').attributes('aria-label')).toBe('Áreas');
    expect(link(wrapper, 'service').text()).toContain('12');
    expect(link(wrapper, 'crm').attributes('aria-current')).toBe('true');
    expect(link(wrapper, 'service').attributes('aria-current')).toBeUndefined();
    expect(wrapper.find('nav [data-rail-item="settings"]').exists()).toBe(
      false
    );
  });

  it('tells which area is under the mouse, and none outside of them', async () => {
    const wrapper = await mountRail({ entries: ENTRIES });

    await wrapper.get('[data-rail-item="service"]').trigger('mouseenter');
    await wrapper.get('[data-rail-item="overview"]').trigger('mouseenter');
    await wrapper.get('[data-rail-item="social-home"]').trigger('mouseenter');
    expect(wrapper.emitted('hover')).toEqual([['service'], [null], [null]]);

    await wrapper.get('[data-rail-item="crm"]').trigger('click');
    expect(wrapper.emitted('select')).toEqual([['crm']]);
  });

  describe('in a system without areas', () => {
    const mountSystem = slots =>
      mountRail(
        { overview: null, settings: null, areas: [], entries: ENTRIES },
        slots
      );

    it('lists the screens of the system, each one a link', async () => {
      const wrapper = await mountSystem();

      expect(names(wrapper)).toEqual(['social-home', 'google-reviews']);
      const home = link(wrapper, 'social-home');
      expect(home.text()).toContain('Início');
      expect(home.attributes('href')).toBe('/social');
      expect(home.attributes('aria-current')).toBe('true');
      const reviews = link(wrapper, 'google-reviews');
      expect(reviews.attributes('href')).toBe('/reviews');
      expect(reviews.attributes('aria-current')).toBeUndefined();
      expect(reviews.text()).toContain('4');
    });

    it('does not open a panel of screens from them', async () => {
      const wrapper = await mountSystem();
      await wrapper.get('[data-rail-item="google-reviews"]').trigger('click');
      expect(wrapper.emitted('select')).toBeUndefined();
    });

    it('has no settings when the system has none', async () => {
      const wrapper = await mountSystem();
      expect(wrapper.find('[data-rail-item="settings"]').exists()).toBe(false);
    });
  });

  it('keeps the screens of a system between the overview and the areas', async () => {
    const wrapper = await mountRail({
      entries: ENTRIES,
      needsYou: { ...OVERVIEW, label: 'Precisa de você' },
    });

    expect(names(wrapper)).toEqual([
      'overview',
      'needs-you',
      'social-home',
      'google-reviews',
      'service',
      'crm',
      'settings',
    ]);
  });

  it('shows the way to the other systems above the menu', async () => {
    const wrapper = await mountRail(
      {},
      {
        top: '<b data-top>Conta</b>',
        system: '<a data-system-switcher>Sistemas</a>',
      }
    );
    const order = wrapper
      .findAll('[data-top], [data-system-switcher], [data-rail-item]')
      .map(
        node =>
          node.attributes('data-rail-item') ||
          (node.attributes('data-top') === undefined ? 'system' : 'top')
      );

    expect(order.slice(0, 3)).toEqual(['top', 'system', 'overview']);
    // It is not an area: the panel of the area under the mouse closes.
    await wrapper.get('[data-system-switcher]').trigger('mouseenter');
    await wrapper
      .get('[data-system-switcher]')
      .element.parentElement.dispatchEvent(new Event('mouseenter'));
    expect(wrapper.emitted('hover')).toEqual([[null]]);
  });

  it('leaves no empty place for a person with a single system', async () => {
    const wrapper = await mountRail({}, { top: '<b data-top>Conta</b>' });
    expect(wrapper.find('[data-system-switcher]').exists()).toBe(false);
    expect(
      wrapper.get('[data-top]').element.parentElement.nextElementSibling.tagName
    ).toBe('NAV');
  });
});
