import { mount } from '@vue/test-utils';
import SidebarGroupHeader from '../SidebarGroupHeader.vue';

vi.mock('vue-router', () => ({
  useRouter: () => ({ resolve: to => ({ href: `/${to.name}` }) }),
}));
vi.mock('dashboard/composables/store.js', () => ({
  useMapGetter: () => ({ value: null }),
}));

const mountHeader = props =>
  mount(SidebarGroupHeader, { props: { label: 'Ligações', ...props } });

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

  it('shows what waits in a closed group, and not twice when it is open', async () => {
    const wrapper = mountHeader({ expandable: true, unreadCount: 6 });
    expect(wrapper.text()).toContain('6');
    await wrapper.setProps({ isExpanded: true });
    expect(wrapper.text()).not.toContain('6');
  });

  it('keeps the number when closed with another screen of the group open', () => {
    const wrapper = mountHeader({
      expandable: true,
      hasActiveChild: true,
      unreadCount: 6,
    });
    expect(wrapper.text()).toContain('6');
  });

  it('opens the group by its name and folds it by the arrow', async () => {
    const wrapper = mountHeader({
      to: { name: 'call_log' },
      expandable: true,
      isExpanded: true,
    });
    await wrapper.get('.i-lucide-chevron-up').trigger('click');
    expect(wrapper.emitted('fold')).toHaveLength(1);
    expect(wrapper.emitted('toggle')).toBeUndefined();
  });
});
