import { mount } from '@vue/test-utils';
import MenuSimulator from '../MenuSimulator.vue';

vi.mock('vue-i18n', () => ({
  useI18n: () => ({
    t: (key, params) => (params ? `${key} ${JSON.stringify(params)}` : key),
  }),
}));

const draft = (extra = {}) => ({
  id: null,
  name: '[TESTE] Menu',
  greeting: 'Para suporte, digite 2.',
  max_attempts: 3,
  options: [{ digit: '2', label: 'Suporte', action: 'team', target_id: 7 }],
  fallback: { action: 'inbox' },
  ...extra,
});

const byTest = (wrapper, id) => wrapper.find(`[data-test-id="${id}"]`);

describe('MenuSimulator', () => {
  it('plays the unsaved menu with no call', async () => {
    const wrapper = mount(MenuSimulator, {
      props: { menu: draft(), teams: [{ id: 7, name: 'Suporte' }] },
    });
    expect(byTest(wrapper, 'call-menu-simulator-log').text()).toContain(
      'Para suporte, digite 2.'
    );

    await byTest(wrapper, 'call-menu-simulator-key-2').trigger('click');
    expect(byTest(wrapper, 'call-menu-simulator-log').text()).toContain(
      'RINGS_TEAM'
    );
    expect(byTest(wrapper, 'call-menu-simulator-choice').text()).toContain(
      '2 · Suporte'
    );
    expect(
      byTest(wrapper, 'call-menu-simulator-key-1').attributes('disabled')
    ).toBeDefined();

    await byTest(wrapper, 'call-menu-simulator-restart').trigger('click');
    expect(byTest(wrapper, 'call-menu-simulator-choice').exists()).toBe(false);
  });

  it('asks to complete the menu first', () => {
    const wrapper = mount(MenuSimulator, {
      props: { menu: draft({ greeting: '' }) },
    });
    expect(byTest(wrapper, 'call-menu-simulator-incomplete').exists()).toBe(
      true
    );
  });

  it('starts over when the form changes', async () => {
    const wrapper = mount(MenuSimulator, { props: { menu: draft() } });
    await byTest(wrapper, 'call-menu-simulator-no-key').trigger('click');
    expect(byTest(wrapper, 'call-menu-simulator-log').text()).toContain(
      'NO_INPUT'
    );
    await wrapper.setProps({ menu: draft({ greeting: 'Olá de novo' }) });
    const log = byTest(wrapper, 'call-menu-simulator-log').text();
    expect(log).toContain('Olá de novo');
    expect(log).not.toContain('NO_INPUT');
  });
});
