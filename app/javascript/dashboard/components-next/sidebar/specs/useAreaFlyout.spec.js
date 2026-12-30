import { mount } from '@vue/test-utils';
import { nextTick, ref } from 'vue';
import { useAreaFlyout } from '../useAreaFlyout';

let wrapper;
const start = (isEnabled = ref(true)) => {
  let flyout;
  wrapper = mount({
    setup() {
      flyout = useAreaFlyout(isEnabled);
      return () => null;
    },
  });
  return flyout;
};

describe('useAreaFlyout', () => {
  beforeEach(() => vi.useFakeTimers());
  afterEach(() => {
    wrapper.unmount();
    document.body.innerHTML = '';
    vi.useRealTimers();
  });

  it('opens at once and waits before changing to another area', () => {
    const { flyoutName, hoverArea, keepFlyout } = start();
    hoverArea('crm');
    expect(flyoutName.value).toBe('crm');
    // On the way to the panel the mouse crosses the icon below.
    hoverArea('marketing');
    vi.advanceTimersByTime(100);
    keepFlyout();
    vi.runAllTimers();
    expect(flyoutName.value).toBe('crm');
    hoverArea('marketing');
    vi.runAllTimers();
    expect(flyoutName.value).toBe('marketing');
  });

  it('closes after the mouse leaves, not while a menu of the panel is open', () => {
    const { flyoutName, openFlyout, leaveFlyout } = start();
    openFlyout('service');
    document.body.innerHTML = '<div data-popover-content></div>';
    leaveFlyout();
    vi.advanceTimersByTime(1000);
    expect(flyoutName.value).toBe('service');
    document.body.innerHTML = '';
    vi.advanceTimersByTime(1000);
    expect(flyoutName.value).toBeNull();
  });

  it('closes with Escape', () => {
    const { flyoutName, openFlyout } = start();
    openFlyout('service');
    document.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape' }));
    expect(flyoutName.value).toBeNull();
  });

  it('does nothing while the panel is fixed on the screen', async () => {
    const isEnabled = ref(true);
    const { flyoutName, openFlyout } = start(isEnabled);
    openFlyout('service');
    isEnabled.value = false;
    await nextTick();
    expect(flyoutName.value).toBeNull();
    openFlyout('crm');
    expect(flyoutName.value).toBeNull();
  });
});
