import { mount } from '@vue/test-utils';
import { nextTick, ref } from 'vue';
import SidebarAreaPanel from '../SidebarAreaPanel.vue';

vi.mock('../provider', () => ({
  useSidebarContext: () => ({
    expandedItem: ref(null),
    setExpandedItem: vi.fn(),
  }),
}));

const mountPanel = () => {
  const opened = [];
  const Item = {
    name: 'SidebarGroup',
    setup: () => ({ open: () => opened.push('screen') }),
    template:
      '<li><a href="/funis" @click.prevent="open">Funis</a><a href="/all" aria-expanded="false">Grupo</a></li>',
  };
  const wrapper = mount(SidebarAreaPanel, {
    props: { label: 'CRM', items: [{ name: 'Funis' }] },
    global: { stubs: { SidebarGroup: Item } },
  });
  return { wrapper, opened };
};

describe('SidebarAreaPanel', () => {
  beforeEach(() => vi.useFakeTimers());
  afterEach(() => vi.useRealTimers());

  // Closing before the link handled the click unmounts it, and in a browser the
  // screen never opens.
  it('says a screen was chosen only after the link opened it', async () => {
    const { wrapper, opened } = mountPanel();

    await wrapper.get('a[href="/funis"]').trigger('click');
    await nextTick();
    expect(opened).toEqual(['screen']);
    expect(wrapper.emitted('choose')).toBeUndefined();

    vi.runAllTimers();
    expect(wrapper.emitted('choose')).toHaveLength(1);
  });

  it('keeps the panel for a group being unfolded or a new tab', async () => {
    const { wrapper } = mountPanel();

    await wrapper.get('a[aria-expanded]').trigger('click');
    await wrapper.get('a[href="/funis"]').trigger('click', { ctrlKey: true });
    vi.runAllTimers();

    expect(wrapper.emitted('choose')).toBeUndefined();
  });
});
