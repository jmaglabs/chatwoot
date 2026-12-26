import { enableAutoUnmount, mount } from '@vue/test-utils';
import AiPageTabs from '../components/AiPageTabs.vue';

enableAutoUnmount(afterEach);

const TABS = [
  { key: 'one', label: 'Primeira' },
  { key: 'two', label: 'Segunda' },
  { key: 'three', label: 'Terceira' },
];
const mountTabs = (props = {}) =>
  mount(AiPageTabs, {
    attachTo: document.body,
    props: { tabs: TABS, active: 'one', testidPrefix: 'tab', ...props },
  });
const tab = (wrapper, key) => wrapper.get(`[data-testid="tab-${key}"]`);
const press = (wrapper, key, name) =>
  tab(wrapper, key).trigger('keydown', { key: name });
const focused = () => document.activeElement.dataset.testid;

describe('AiPageTabs', () => {
  it('ties each tab to its panel only when it is told their ids', () => {
    const plain = mountTabs();
    expect(tab(plain, 'one').attributes('id')).toBeUndefined();
    expect(tab(plain, 'one').attributes('aria-controls')).toBeUndefined();

    const wrapper = mountTabs({ idPrefix: 'box', label: 'Partes' });
    expect(wrapper.get('[role="tablist"]').attributes('aria-label')).toBe(
      'Partes'
    );
    expect(tab(wrapper, 'two').attributes('id')).toBe('box-tab-two');
    expect(tab(wrapper, 'two').attributes('aria-controls')).toBe(
      'box-panel-two'
    );
  });

  it('is one stop of the Tab key: the open tab', () => {
    const wrapper = mountTabs({ active: 'two' });
    expect(
      wrapper.findAll('[role="tab"]').map(item => item.attributes('tabindex'))
    ).toEqual(['-1', '0', '-1']);
    expect(tab(wrapper, 'two').attributes('aria-selected')).toBe('true');
    expect(tab(wrapper, 'one').attributes('aria-selected')).toBe('false');
  });

  it('moves with the arrows, Home and End, and goes around', async () => {
    const wrapper = mountTabs();
    await press(wrapper, 'one', 'ArrowRight');
    expect(focused()).toBe('tab-two');
    await press(wrapper, 'two', 'ArrowLeft');
    expect(focused()).toBe('tab-one');
    await press(wrapper, 'one', 'ArrowLeft');
    expect(focused()).toBe('tab-three');
    await press(wrapper, 'three', 'Home');
    expect(focused()).toBe('tab-one');
    await press(wrapper, 'one', 'End');
    expect(focused()).toBe('tab-three');
    // Moving does not open: Enter and Space do (a button's click).
    expect(wrapper.emitted('select')).toBeUndefined();
    await tab(wrapper, 'three').trigger('click');
    expect(wrapper.emitted('select')).toEqual([['three']]);
  });

  it('mirrors the side arrows from right to left', async () => {
    const wrapper = mountTabs();
    wrapper.element.style.direction = 'rtl';
    await press(wrapper, 'one', 'ArrowLeft');
    expect(focused()).toBe('tab-two');
  });

  it('says in the tab that something must be fixed', () => {
    const wrapper = mountTabs({
      tabs: [TABS[0], { ...TABS[1], problem: 'precisa de ajuste' }],
    });
    expect(tab(wrapper, 'two').text()).toContain('precisa de ajuste');
    expect(tab(wrapper, 'one').text()).toBe('Primeira');
  });
});
