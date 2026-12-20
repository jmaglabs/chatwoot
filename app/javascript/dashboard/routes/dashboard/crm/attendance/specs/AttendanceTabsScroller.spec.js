import { flushPromises, mount } from '@vue/test-utils';
import AttendanceTabsScroller from '../AttendanceTabsScroller.vue';

// jsdom has no layout: give the row the sizes of a 320px phone by hand.
const sizeRow = (wrapper, { scrollWidth, clientWidth, scrollLeft = 0 }) => {
  const el = wrapper.find('[data-testid="attendance-tabs-scroller"]').element;
  Object.defineProperty(el, 'scrollWidth', {
    value: scrollWidth,
    configurable: true,
  });
  Object.defineProperty(el, 'clientWidth', {
    value: clientWidth,
    configurable: true,
  });
  el.scrollLeft = scrollLeft;
  el.scrollBy = vi.fn();
  return el;
};

const mountRow = (props = {}) =>
  mount(AttendanceTabsScroller, {
    props,
    slots: {
      default:
        '<div><button>Fila</button><button>Com a IA</button><button>Histórico</button></div>',
    },
  });

const has = (wrapper, id) => wrapper.find(`[data-testid="${id}"]`).exists();

describe('AttendanceTabsScroller', () => {
  it('shows no arrow when the tabs fit', async () => {
    const wrapper = mountRow();
    const el = sizeRow(wrapper, { scrollWidth: 300, clientWidth: 300 });
    el.dispatchEvent(new Event('scroll'));
    await flushPromises();
    expect(has(wrapper, 'attendance-tabs-before')).toBe(false);
    expect(has(wrapper, 'attendance-tabs-after')).toBe(false);
  });

  it('shows that more tabs follow, and scrolls to them on the arrow', async () => {
    const wrapper = mountRow();
    const el = sizeRow(wrapper, { scrollWidth: 420, clientWidth: 288 });
    el.dispatchEvent(new Event('scroll'));
    await flushPromises();
    expect(has(wrapper, 'attendance-tabs-before')).toBe(false);
    expect(has(wrapper, 'attendance-tabs-after')).toBe(true);

    await wrapper
      .find('[data-testid="attendance-tabs-after"]')
      .trigger('click');
    expect(el.scrollBy).toHaveBeenCalledWith({ left: 120, behavior: 'smooth' });
  });

  it('shows the arrow back once scrolled to the end', async () => {
    const wrapper = mountRow();
    const el = sizeRow(wrapper, {
      scrollWidth: 420,
      clientWidth: 288,
      scrollLeft: 132,
    });
    el.dispatchEvent(new Event('scroll'));
    await flushPromises();
    expect(has(wrapper, 'attendance-tabs-before')).toBe(true);
    expect(has(wrapper, 'attendance-tabs-after')).toBe(false);
  });

  it('brings the active tab into view', async () => {
    const spy = vi.fn();
    Element.prototype.scrollIntoView = spy;
    const wrapper = mountRow({ activeIndex: 0 });
    await flushPromises();
    await wrapper.setProps({ activeIndex: 2 });
    await flushPromises();
    const last = spy.mock.contexts.at(-1);
    expect(last.textContent).toBe('Histórico');
    delete Element.prototype.scrollIntoView;
  });
});
