import {
  BRAIN,
  NARROW_WIDTH,
  brainLayout,
  insidePolygon,
} from '../brainLayout';
import { brainWiring, createSynapses } from '../brainPainter';

const IDS = ['company', 'products', 'sales', 'policies', 'support', 'other'];
const branchesOf = counts =>
  counts.map((count, index) => ({
    id: IDS[index],
    count,
    tone: index % 4,
  }));
const itemsOf = branches =>
  branches.flatMap(({ id, count }) =>
    Array.from({ length: count }, () => ({ branch: id }))
  );
const draw = (counts, width) => {
  const branches = branchesOf(counts);
  return brainLayout({ branches, items: itemsOf(branches), width });
};
// Back from the screen to the box the brain is drawn in.
const inBox = (layout, { x, y }) => [
  (x - layout.brain.x) / layout.brain.scale,
  (y - layout.brain.y) / layout.brain.scale,
];

describe('layout of the brain', () => {
  it.each([290, 343, NARROW_WIDTH, 1100])(
    'keeps one neuron per piece inside the brain at %ipx',
    width => {
      const layout = draw([12, 90, 3, 40, 1, 150], width);
      expect(layout.neurons).toHaveLength(296);
      expect(new Set(layout.neurons.map(n => `${n.x},${n.y}`)).size).toBe(296);
      layout.neurons.forEach(neuron => {
        const point = inBox(layout, neuron);
        expect(
          insidePolygon(point, BRAIN.cerebrum) ||
            insidePolygon(point, BRAIN.cerebellum)
        ).toBe(true);
        expect(
          Math.hypot(neuron.x - layout.hub.x, neuron.y - layout.hub.y)
        ).toBeGreaterThan(layout.hub.r);
      });
    }
  );

  it.each([290, 343, 700, 1100])(
    'writes the labels inside the map without overlap at %ipx',
    width => {
      const layout = draw([5, 5, 5, 5, 5, 5], width);
      const labels = layout.regions.map(region => region.label);
      labels.forEach((label, index) => {
        expect(label.x - label.width / 2).toBeGreaterThanOrEqual(0);
        expect(label.x + label.width / 2).toBeLessThanOrEqual(width);
        expect(label.y).toBeGreaterThan(0);
        expect(label.y).toBeLessThan(layout.height);
        labels.slice(index + 1).forEach(other => {
          const apartX =
            Math.abs(label.x - other.x) >= (label.width + other.width) / 2;
          const apartY = Math.abs(label.y - other.y) >= 34;
          expect(apartX || apartY).toBe(true);
        });
      });
    }
  );

  it('draws the same map every time, and a brain even with nothing', () => {
    expect(draw([4, 7], 343)).toEqual(draw([4, 7], 343));
    const empty = draw([], 343);
    expect(empty.neurons).toEqual([]);
    expect(empty.tissue.length).toBeGreaterThan(100);
    expect(empty.height).toBeGreaterThan(200);
  });

  it('sparks what waits for approval without tying it to an item', () => {
    const layout = brainLayout({
      branches: [{ id: 'review', count: 40, tone: 4, attention: true }],
      items: [],
      width: 343,
    });
    expect(layout.neurons).toHaveLength(12);
    expect(layout.neurons.every(neuron => neuron.item === null)).toBe(true);
  });

  it('wires the links, the subjects and the synapses that run on them', () => {
    const layout = draw([3, 3, 3], 343);
    const edges = brainWiring(layout, [
      { a: 0, b: 1, strength: 0.5 },
      { a: 0, b: 4, strength: 0.4 },
    ]);
    const kinds = kind => edges.filter(edge => edge.kind === kind);
    expect(kinds('link')).toHaveLength(2);
    // Between two subjects that have a link.
    expect(kinds('tract')).toHaveLength(1);
    expect(kinds('trunk')).toHaveLength(3);
    expect(kinds('twig')).toHaveLength(9);

    const all = createSynapses(layout, edges, null, 20);
    expect(all.pulses).toHaveLength(20);
    for (let i = 0; i < 100; i += 1) all.step(0.1);
    expect(all.pulses).toHaveLength(20);

    // A picked neuron with no link still pulses, only on what reaches it.
    const lone = layout.neurons.findIndex(neuron => neuron.item === 8);
    const one = createSynapses(layout, edges, lone, 20);
    expect(one.pulses.length).toBeGreaterThan(0);
    one.pulses.forEach(({ edge }) => {
      expect(edge.kind === 'trunk' || edge.ends.includes(lone)).toBe(true);
    });
  });
});
