import { NARROW_WIDTH, mapLayout, wrapLabel } from '../knowledgeMap';

const branches = count =>
  Array.from({ length: count }, (_, index) => ({
    id: `b${index}`,
    count: index + 1,
    text: `Atendimento ao cliente ${index} · ${index + 1}`,
  }));

describe('wrapLabel', () => {
  it('breaks between words', () => {
    expect(wrapLabel('Memória da empresa · 12', 12)).toEqual([
      'Memória da',
      'empresa · 12',
    ]);
  });

  it('keeps the count with the last word, or drops the dot', () => {
    const text = label => `${label}\u00a0·\u00a016`;

    expect(wrapLabel(text('Para aprovar'), 16)).toEqual([
      'Para',
      'aprovar\u00a0·\u00a016',
    ]);
    expect(wrapLabel(text('Atendimento'), 15)).toEqual(['Atendimento 16']);
    expect(wrapLabel(text('Atendimento'), 12)).toEqual(['Atendimento', '16']);
  });

  it('splits only a word longer than a whole line', () => {
    expect(wrapLabel('Internacionalização 3', 10)).toEqual([
      'Internacio',
      'nalização',
      '3',
    ]);
  });
});

describe('mapLayout', () => {
  const inside = ({ width, height }, point) =>
    point.x >= 0 && point.x <= width && point.y >= 0 && point.y <= height;

  [288, 343, NARROW_WIDTH, 800].forEach(width => {
    [0, 1, 2, 3, 13, 20].forEach(count => {
      it(`keeps ${count} branches inside ${width}px`, () => {
        const layout = mapLayout(branches(count), width);

        expect(layout.width).toBe(width);
        expect(layout.nodes).toHaveLength(count);
        expect(inside(layout, layout.center)).toBe(true);
        layout.nodes.forEach(node => {
          expect(inside(layout, node)).toBe(true);
          expect(node.dots.every(dot => inside(layout, dot))).toBe(true);
          expect(node.path.startsWith('M')).toBe(true);
          expect(node.path).not.toContain('NaN');
        });
      });
    });
  });

  it('keeps branch ends apart, on phones and on wide screens', () => {
    [288, 800].forEach(width => {
      const { nodes, center } = mapLayout(branches(20), width);
      nodes.forEach((node, index) => {
        expect(
          Math.hypot(node.x - center.x, node.y - center.y)
        ).toBeGreaterThan(center.r + 30);
        nodes.slice(index + 1).forEach(other => {
          expect(
            Math.hypot(node.x - other.x, node.y - other.y)
          ).toBeGreaterThan(60);
        });
      });
    });
  });

  it('uses two columns on a phone', () => {
    const { nodes, width } = mapLayout(branches(5), 288);
    const columns = new Set(nodes.map(node => node.x));

    expect(columns.size).toBe(2);
    expect([...columns].reduce((sum, x) => sum + x, 0)).toBe(width);
  });

  it('draws one dot per item, up to a limit', () => {
    const { nodes } = mapLayout(
      [
        { count: 3, text: 'a' },
        { count: 300, text: 'b' },
      ],
      800
    );

    expect(nodes.map(node => node.dots.length)).toEqual([3, 14]);
  });

  it('leaves room for the zoom buttons under a long last label', () => {
    const { nodes, height } = mapLayout(branches(20), 288);
    const lowest = Math.max(
      ...nodes.map(node => node.y + 42 + (node.lines.length - 1) * 15)
    );

    expect(height - lowest).toBeGreaterThanOrEqual(44);
  });

  it('has a width before the screen was measured', () => {
    expect(mapLayout([], 0).width).toBeGreaterThan(0);
  });
});
