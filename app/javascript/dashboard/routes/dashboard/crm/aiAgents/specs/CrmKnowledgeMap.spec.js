import { flushPromises, mount } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import CrmKnowledgeMap from '../components/CrmKnowledgeMap.vue';
import { brainLayout } from '../brainLayout';

withFullI18n();

const BRANCHES = [
  { id: 'sales', label: 'Sales', count: 2 },
  { id: 'review', label: 'To approve', count: 1, attention: true },
];
const ITEMS = [
  {
    key: 'text-1',
    branch: 'sales',
    kind: 'text',
    id: 1,
    title: 'Delivery deadline',
    content: 'Shipping takes five days by carrier.',
    subject: 'sales',
    active: true,
  },
  {
    key: 'fact-2',
    branch: 'sales',
    kind: 'fact',
    id: 2,
    title: '',
    content: 'The carrier counts the shipping deadline from payment.',
    subject: 'sales',
    active: false,
  },
];

const mountMap = () =>
  mount(CrmKnowledgeMap, {
    props: { branches: BRANCHES, items: ITEMS, total: 2 },
    global: { stubs: { Icon: true } },
    attachTo: document.body,
  });

const find = (wrapper, id) => wrapper.get(`[data-testid="${id}"]`);
const has = (wrapper, id) => wrapper.find(`[data-testid="${id}"]`).exists();
// Where the centre is drawn and how big: the view of the map.
const view = wrapper => {
  const { left, top, width } = find(wrapper, 'knowledge-map-center').element
    .style;
  return [left, top, width].map(value => Math.round(parseFloat(value)));
};

const pointer = async (target, type, x, y, pointerId = 1) => {
  const event = new MouseEvent(type, {
    bubbles: true,
    clientX: x,
    clientY: y,
    button: 0,
  });
  Object.defineProperty(event, 'pointerId', { value: pointerId });
  target.element.dispatchEvent(event);
  await flushPromises();
};

// Where the neuron of an item is, for the width the map takes with no screen.
const placeOf = index => {
  const { neurons } = brainLayout({
    branches: BRANCHES.map((branch, i) => ({ ...branch, tone: i ? 4 : 0 })),
    items: ITEMS,
    width: 360,
  });
  return neurons.find(neuron => neuron.item === index);
};

describe('CrmKnowledgeMap', () => {
  let wrapper;
  beforeEach(() => {
    wrapper = mountMap();
  });
  afterEach(() => wrapper.unmount());

  it('opens a region and the centre from their labels', async () => {
    await find(wrapper, 'knowledge-map-branch-sales').trigger('click');
    await find(wrapper, 'knowledge-map-branch-review').trigger('click');
    await find(wrapper, 'knowledge-map-center').trigger('click');
    await find(wrapper, 'knowledge-map-legend-sales').trigger('click');

    expect(wrapper.emitted('select')).toEqual([
      ['sales'],
      ['review'],
      [''],
      ['sales'],
    ]);
  });

  it('shows a piece when its neuron is tapped and goes to what is linked', async () => {
    const stage = find(wrapper, 'knowledge-map-canvas');
    const { x, y } = placeOf(0);
    await stage.trigger('click', { clientX: x + 4, clientY: y - 4 });
    await flushPromises();

    const detail = () => find(wrapper, 'knowledge-map-detail').text();
    expect(detail()).toContain('Delivery deadline');
    expect(detail()).toContain('Text · Sales');

    await find(wrapper, 'knowledge-map-linked').trigger('click');
    expect(detail()).toContain('counts the shipping deadline');
    expect(detail()).toContain('Turned off');

    await find(wrapper, 'knowledge-map-detail-open').trigger('click');
    expect(wrapper.emitted('open')).toEqual([[ITEMS[1]]]);

    await find(wrapper, 'knowledge-map-detail-close').trigger('click');
    expect(has(wrapper, 'knowledge-map-detail')).toBe(false);
    // Nothing of this opened a part of the list.
    expect(wrapper.emitted('select')).toBeUndefined();
  });

  it('walks the neurons with the arrows and leaves with escape', async () => {
    const stage = find(wrapper, 'knowledge-map-canvas');
    await stage.trigger('keydown.right');
    const first = find(wrapper, 'knowledge-map-detail').text();
    await stage.trigger('keydown.right');
    expect(find(wrapper, 'knowledge-map-detail').text()).not.toBe(first);
    await stage.trigger('keydown.left');
    expect(find(wrapper, 'knowledge-map-detail').text()).toBe(first);
    await stage.trigger('keydown.esc');
    expect(has(wrapper, 'knowledge-map-detail')).toBe(false);
  });

  it('zooms with the buttons and goes back to the centre', async () => {
    const [x, y, size] = view(wrapper);

    await find(wrapper, 'knowledge-map-zoom-in').trigger('click');
    expect(view(wrapper)[2]).toBeCloseTo(size * 1.25, -0.5);
    await find(wrapper, 'knowledge-map-zoom-out').trigger('click');
    await find(wrapper, 'knowledge-map-zoom-out').trigger('click');
    expect(view(wrapper)[2]).toBeCloseTo(size * 0.8, -0.5);
    await find(wrapper, 'knowledge-map-center-view').trigger('click');
    expect(view(wrapper)).toEqual([x, y, size]);
  });

  it('moves when dragged and opens nothing at the end of the drag', async () => {
    const stage = find(wrapper, 'knowledge-map-canvas');
    const [x, y, size] = view(wrapper);

    await pointer(stage, 'pointerdown', 100, 100);
    await pointer(stage, 'pointermove', 140, 130);
    await pointer(stage, 'pointerup', 140, 130);
    await find(wrapper, 'knowledge-map-branch-sales').trigger('click');

    const [movedX, movedY, movedSize] = view(wrapper);
    expect(movedX - x).toBeCloseTo(40, -0.5);
    expect(movedY - y).toBeCloseTo(30, -0.5);
    expect(movedSize).toBe(size);
    expect(wrapper.emitted('select')).toBeUndefined();

    // The next plain tap opens again.
    await pointer(stage, 'pointerdown', 100, 100);
    await pointer(stage, 'pointerup', 100, 100);
    await find(wrapper, 'knowledge-map-branch-sales').trigger('click');
    expect(wrapper.emitted('select')).toEqual([['sales']]);
  });

  it('gives back what moved when the page takes the gesture to scroll', async () => {
    const stage = find(wrapper, 'knowledge-map-canvas');
    const start = view(wrapper);

    await pointer(stage, 'pointerdown', 100, 100);
    await pointer(stage, 'pointermove', 100, 80);
    await pointer(stage, 'pointercancel', 100, 60);

    expect(view(wrapper)).toEqual(start);
  });

  it('zooms with two fingers', async () => {
    const stage = find(wrapper, 'knowledge-map-canvas');
    const size = view(wrapper)[2];

    await pointer(stage, 'pointerdown', 100, 100, 1);
    await pointer(stage, 'pointerdown', 200, 100, 2);
    await pointer(stage, 'pointermove', 300, 100, 2);

    expect(view(wrapper)[2]).toBeCloseTo(size * 2, -0.5);
  });

  it('leaves the page scrolling after two fingers that barely moved', async () => {
    const stage = find(wrapper, 'knowledge-map-canvas');
    const start = view(wrapper);

    await pointer(stage, 'pointerdown', 100, 100, 1);
    await pointer(stage, 'pointerdown', 200, 100, 2);
    await pointer(stage, 'pointermove', 210, 100, 2);
    expect(stage.classes()).toContain('touch-pan-y');
    await pointer(stage, 'pointerup', 100, 100, 1);
    await pointer(stage, 'pointerup', 210, 100, 2);

    expect(view(wrapper)).toEqual(start);
  });

  it('keeps a real pinch and lets one finger move the map then', async () => {
    const stage = find(wrapper, 'knowledge-map-canvas');
    const size = view(wrapper)[2];

    await pointer(stage, 'pointerdown', 100, 100, 1);
    await pointer(stage, 'pointerdown', 200, 100, 2);
    await pointer(stage, 'pointermove', 250, 100, 2);
    await pointer(stage, 'pointerup', 100, 100, 1);
    await pointer(stage, 'pointerup', 250, 100, 2);

    expect(view(wrapper)[2]).toBeCloseTo(size * 1.5, -0.5);
    expect(stage.classes()).toContain('touch-none');
  });
});
