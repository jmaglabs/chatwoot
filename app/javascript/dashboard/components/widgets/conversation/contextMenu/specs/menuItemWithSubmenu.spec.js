import { mount } from '@vue/test-utils';
import { ref } from 'vue';
import MenuItemWithSubmenu from '../menuItemWithSubmenu.vue';

const screen = { width: 1280, hoverNone: false };

vi.mock('@vueuse/core', async importOriginal => ({
  ...(await importOriginal()),
  useWindowSize: () => ({ width: ref(screen.width), height: ref(800) }),
  useElementBounding: () => ({
    bottom: ref(100),
    right: ref(200),
    left: ref(40),
  }),
  useMediaQuery: () => ref(screen.hoverNone),
}));

const mountItem = () =>
  mount(MenuItemWithSubmenu, {
    props: { option: { label: 'Atribuir etiqueta', icon: 'tag' } },
    slots: { default: '<button class="label">teste</button>' },
    global: { stubs: { FluentIcon: true } },
  });

describe('menuItemWithSubmenu', () => {
  it('keeps the desktop submenu beside the menu, with no extra layer', () => {
    Object.assign(screen, { width: 1280, hoverNone: false });
    const wrapper = mountItem();
    expect(wrapper.find('.submenu').classes()).toContain('left-full');
    expect(wrapper.classes()).not.toContain('hover:z-20');
    expect(wrapper.classes()).not.toContain('z-20');
  });

  it('lifts the item above later rows when the submenu opens under it', async () => {
    Object.assign(screen, { width: 330, hoverNone: true });
    const wrapper = mountItem();
    expect(wrapper.find('.submenu').classes()).toContain('top-full');
    expect(wrapper.classes()).toContain('hover:z-20');

    await wrapper.trigger('click');
    expect(wrapper.classes()).toContain('z-20');
    expect(wrapper.find('.submenu').classes()).toContain('!block');
    wrapper.unmount();
  });
});
