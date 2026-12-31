import { mount } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import CrmKnowledgeMap from '../components/CrmKnowledgeMap.vue';

withFullI18n();

const BRANCHES = [
  { id: 'sales', label: 'Sales', count: 2 },
  { id: 'review', label: 'To approve', count: 1, attention: true },
];

const mountMap = () =>
  mount(CrmKnowledgeMap, {
    props: { branches: BRANCHES, total: 2 },
    attachTo: document.body,
  });

const find = (wrapper, id) => wrapper.get(`[data-testid="${id}"]`);
const transform = wrapper =>
  wrapper.get('pattern').attributes('patternTransform');

const pointer = async (target, type, x, y, pointerId = 1) => {
  const event = new MouseEvent(type, {
    bubbles: true,
    clientX: x,
    clientY: y,
    button: 0,
  });
  Object.defineProperty(event, 'pointerId', { value: pointerId });
  target.element.dispatchEvent(event);
  await target.vm?.$nextTick();
};

describe('CrmKnowledgeMap', () => {
  it('opens a branch and the centre, by click and by keyboard', async () => {
    const wrapper = mountMap();

    await find(wrapper, 'knowledge-map-branch-sales').trigger('click');
    await find(wrapper, 'knowledge-map-branch-review').trigger('keydown.enter');
    await find(wrapper, 'knowledge-map-center').trigger('keydown.space');

    expect(wrapper.emitted('select')).toEqual([['sales'], ['review'], ['']]);
    wrapper.unmount();
  });

  it('dashes what waits for approval', () => {
    const wrapper = mountMap();
    const dashes = wrapper
      .findAll('path[stroke-width="2"][opacity]')
      .map(path => path.attributes('stroke-dasharray'));

    expect(dashes).toEqual([undefined, '5 5']);
    wrapper.unmount();
  });

  it('zooms with the buttons and goes back to the centre', async () => {
    const wrapper = mountMap();
    const start = transform(wrapper);

    await find(wrapper, 'knowledge-map-zoom-in').trigger('click');
    expect(transform(wrapper)).toContain('scale(1.25)');
    await find(wrapper, 'knowledge-map-zoom-out').trigger('click');
    await find(wrapper, 'knowledge-map-zoom-out').trigger('click');
    expect(transform(wrapper)).toContain('scale(0.8)');
    await find(wrapper, 'knowledge-map-center-view').trigger('click');
    expect(transform(wrapper)).toBe(start);
    wrapper.unmount();
  });

  it('moves when dragged and opens nothing at the end of the drag', async () => {
    const wrapper = mountMap();
    const canvas = find(wrapper, 'knowledge-map-canvas');

    await pointer(canvas, 'pointerdown', 100, 100);
    await pointer(canvas, 'pointermove', 140, 130);
    await pointer(canvas, 'pointerup', 140, 130);
    await find(wrapper, 'knowledge-map-branch-sales').trigger('click');

    expect(transform(wrapper)).toBe('translate(40 30) scale(1)');
    expect(wrapper.emitted('select')).toBeUndefined();

    // The next plain tap opens again.
    await pointer(canvas, 'pointerdown', 100, 100);
    await pointer(canvas, 'pointerup', 100, 100);
    await find(wrapper, 'knowledge-map-branch-sales').trigger('click');
    expect(wrapper.emitted('select')).toEqual([['sales']]);
    wrapper.unmount();
  });

  it('gives back what moved when the page takes the gesture to scroll', async () => {
    const wrapper = mountMap();
    const canvas = find(wrapper, 'knowledge-map-canvas');
    const start = transform(wrapper);

    await pointer(canvas, 'pointerdown', 100, 100);
    await pointer(canvas, 'pointermove', 100, 80);
    await pointer(canvas, 'pointercancel', 100, 60);

    expect(transform(wrapper)).toBe(start);
    wrapper.unmount();
  });

  it('zooms with two fingers', async () => {
    const wrapper = mountMap();
    const canvas = find(wrapper, 'knowledge-map-canvas');

    await pointer(canvas, 'pointerdown', 100, 100, 1);
    await pointer(canvas, 'pointerdown', 200, 100, 2);
    await pointer(canvas, 'pointermove', 300, 100, 2);

    expect(transform(wrapper)).toContain('scale(2)');
    wrapper.unmount();
  });
});
