import { flushPromises, mount } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import InboxListHeader from '../InboxListHeader.vue';

vi.mock('dashboard/composables/store', () => ({
  useStore: () => ({ dispatch: vi.fn(() => Promise.resolve()) }),
}));
vi.mock('dashboard/composables', () => ({
  useAlert: vi.fn(),
  useTrack: vi.fn(),
}));

withFullI18n('pt_BR');

const ButtonStub = {
  inheritAttrs: false,
  props: ['label'],
  emits: ['click'],
  template:
    '<button :data-test="$attrs[\'data-test\']" @click="$emit(\'click\')">{{ label }}</button>',
};

const mountHeader = () =>
  mount(InboxListHeader, {
    attachTo: document.body,
    global: {
      stubs: {
        NextButton: ButtonStub,
        InboxFilterMenu: { template: '<div data-test="filter-menu" />' },
        InboxDisplayMenu: true,
        InboxOptionMenu: true,
      },
      directives: { onClickaway: {} },
    },
  });

// Places the Filtros button wrapper between `left` and `right` px.
const placeFilterButton = (wrapper, { left, right }) => {
  const anchor = wrapper.get('[data-test="inbox-filter-button"]').element
    .parentElement;
  anchor.getBoundingClientRect = () => ({
    left,
    right,
    top: 0,
    bottom: 24,
    width: right - left,
    height: 24,
  });
};

const openFilterMenu = async (wrapper, { viewport, button }) => {
  window.innerWidth = viewport;
  placeFilterButton(wrapper, button);
  await wrapper.get('[data-test="inbox-filter-button"]').trigger('click');
  return wrapper.get('[data-test="filter-menu"]');
};

describe('InboxListHeader filter panel', () => {
  const originalWidth = window.innerWidth;

  afterEach(() => {
    window.innerWidth = originalWidth;
    document.body.innerHTML = '';
  });

  it('opens toward the start of the button when the panel fits', async () => {
    const wrapper = mountHeader();
    const menu = await openFilterMenu(wrapper, {
      viewport: 1024,
      button: { left: 320, right: 400 },
    });

    expect(menu.classes()).toContain('ltr:right-0');
    expect(menu.classes()).not.toContain('ltr:left-0');
    expect(menu.element.style.transform).toBe('');
  });

  it('opens toward the end at 375 px when it fits there', async () => {
    const wrapper = mountHeader();
    const menu = await openFilterMenu(wrapper, {
      viewport: 375,
      button: { left: 44, right: 132 },
    });

    expect(menu.classes()).toContain('ltr:left-0');
    expect(menu.element.style.transform).toBe('');
  });

  it('slides back inside the screen at 320 px when no side fits', async () => {
    // Real layout at 320 px: button 44..132, panel 288 px wide.
    // Start side: -156..132; end side: 44..332. Both leave the screen.
    const wrapper = mountHeader();
    const menu = await openFilterMenu(wrapper, {
      viewport: 320,
      button: { left: 44, right: 132 },
    });

    expect(menu.classes()).toContain('ltr:left-0');
    // 44 - 20 = 24 and 24 + 288 = 312: inside 8..312.
    expect(menu.element.style.transform).toBe('translateX(-20px)');
  });

  it('follows the button when the phone turns with the panel open', async () => {
    const wrapper = mountHeader();
    const menu = await openFilterMenu(wrapper, {
      viewport: 375,
      button: { left: 279, right: 367 },
    });
    expect(menu.classes()).toContain('ltr:right-0');

    // Same panel at 320 px: the button wraps to 44..132.
    window.innerWidth = 320;
    placeFilterButton(wrapper, { left: 44, right: 132 });
    window.dispatchEvent(new Event('resize'));
    await flushPromises();
    expect(menu.classes()).toContain('ltr:left-0');
    expect(menu.element.style.transform).toBe('translateX(-20px)');

    // And back.
    window.innerWidth = 375;
    placeFilterButton(wrapper, { left: 279, right: 367 });
    window.dispatchEvent(new Event('resize'));
    await flushPromises();
    expect(menu.classes()).toContain('ltr:right-0');
    expect(menu.element.style.transform).toBe('');
  });
});
