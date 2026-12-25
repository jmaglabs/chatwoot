import { mount } from '@vue/test-utils';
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

// Places the Filtros button: right edge of its wrapper at `right` px.
const placeFilterButton = (wrapper, right) => {
  const anchor = wrapper.get('[data-test="inbox-filter-button"]').element
    .parentElement;
  anchor.getBoundingClientRect = () => ({
    left: right - 80,
    right,
    top: 0,
    bottom: 24,
    width: 80,
    height: 24,
  });
};

const openFilterMenu = async (wrapper, { viewport, buttonRight }) => {
  window.innerWidth = viewport;
  placeFilterButton(wrapper, buttonRight);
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
      buttonRight: 400,
    });

    expect(menu.classes()).toContain('ltr:right-0');
    expect(menu.classes()).not.toContain('ltr:left-0');
  });

  it('opens toward the end at 320 px, so it stays on screen', async () => {
    const wrapper = mountHeader();
    const menu = await openFilterMenu(wrapper, {
      viewport: 320,
      buttonRight: 120,
    });

    expect(menu.classes()).toContain('ltr:left-0');
    expect(menu.classes()).not.toContain('ltr:right-0');
  });
});
