import { mount } from '@vue/test-utils';
import SidebarGroupHeader from '../SidebarGroupHeader.vue';

vi.mock('vue-router', () => ({
  useRouter: () => ({ resolve: to => ({ href: `/${to.name}` }) }),
}));
vi.mock('dashboard/composables/store.js', () => ({
  useMapGetter: () => ({ value: null }),
}));

const mountHeader = props =>
  mount(SidebarGroupHeader, { props: { label: 'Discador', ...props } });

describe('SidebarGroupHeader', () => {
  it('is a link for a page', async () => {
    const wrapper = mountHeader({ to: { name: 'call_log' } });
    expect(wrapper.element.tagName).toBe('A');
    expect(wrapper.attributes('href')).toBe('/call_log');
    // Ctrl-click opens a new tab instead.
    await wrapper.trigger('click', { ctrlKey: true });
    expect(wrapper.emitted('toggle')).toBeUndefined();
    await wrapper.trigger('click');
    expect(wrapper.emitted('toggle')).toHaveLength(1);
  });

  it('is a button, without an address, for a window', async () => {
    const wrapper = mountHeader({ opensDialog: true });
    expect(wrapper.element.tagName).toBe('BUTTON');
    expect(wrapper.attributes()).toMatchObject({
      type: 'button',
      'aria-haspopup': 'dialog',
    });
    expect(wrapper.attributes('href')).toBeUndefined();
    expect(wrapper.attributes('role')).toBeUndefined();
    await wrapper.trigger('click', { ctrlKey: true });
    expect(wrapper.emitted('toggle')).toHaveLength(1);
  });
});
