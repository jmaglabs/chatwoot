import { mount } from '@vue/test-utils';
import { ref } from 'vue';
import SidebarSection from '../SidebarSection.vue';

const isCollapsed = ref(false);
vi.mock('../provider', () => ({
  useSidebarContext: () => ({ isCollapsed }),
}));

const mountSection = (props = {}) =>
  mount(SidebarSection, {
    props: { name: 'crm', label: 'CRM', ...props },
    slots: { default: '<li data-entry>Funnels</li>' },
  });

describe('SidebarSection', () => {
  beforeEach(() => {
    isCollapsed.value = false;
  });

  it('shows a header that folds the section', async () => {
    const wrapper = mountSection();
    const header = wrapper.find('button');
    expect(header.text()).toBe('CRM');
    expect(header.attributes('aria-expanded')).toBe('true');
    expect(wrapper.find('[data-entry]').isVisible()).toBe(true);
    await header.trigger('click');
    expect(wrapper.emitted('toggle')).toEqual([['crm']]);
  });

  it('hides the entries of a folded section', () => {
    const wrapper = mountSection({ isFolded: true });
    expect(wrapper.find('button').attributes('aria-expanded')).toBe('false');
    expect(wrapper.find('ul').attributes('style')).toContain('display: none');
  });

  it('turns into a divider with every entry in the icon-only sidebar', () => {
    isCollapsed.value = true;
    const wrapper = mountSection({ isFolded: true });
    expect(wrapper.find('button').exists()).toBe(false);
    expect(wrapper.find('[role="separator"]').exists()).toBe(true);
    expect(wrapper.find('ul').attributes('style')).toBeUndefined();
  });
});
