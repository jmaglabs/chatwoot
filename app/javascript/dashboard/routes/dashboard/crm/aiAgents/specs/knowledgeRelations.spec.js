import { relateItems, relatedTo } from '../knowledgeRelations';

const item = (title, content = '', source = null) => ({
  title,
  content,
  source,
});
const pairs = links => links.map(({ a, b }) => `${a}-${b}`).sort();

describe('relations of the Cérebro', () => {
  const items = [
    item('Delivery deadline', 'Shipping takes five days by carrier.'),
    item('Carrier and shipping', 'The delivery deadline counts from payment.'),
    item('Invoice payment', 'Card or bank slip, up to six installments.'),
    item('Installments', 'Card installments carry no interest on payment.'),
    item('Opening hours', 'Monday to Friday, nine to six.'),
  ];

  it('links the pieces that share uncommon words, and only those', () => {
    const links = relateItems(items);
    expect(pairs(links)).toContain('0-1');
    expect(pairs(links)).toContain('2-3');
    expect(links.some(({ a, b }) => a === 4 || b === 4)).toBe(false);
    links.forEach(link => expect(link.strength).toBeGreaterThan(0));
  });

  it('chains the pieces that came from the same file', () => {
    const links = relateItems([
      item('Alpha', '', 'manual.pdf'),
      item('Bravo', '', 'manual.pdf'),
      item('Charlie', '', 'manual.pdf'),
      item('Delta', '', 'other.pdf'),
    ]);
    expect(pairs(links)).toEqual(['0-1', '1-2']);
  });

  it('does not link by accents, case, plurals or one word alone', () => {
    expect(
      pairs(
        relateItems([
          item('Devolução de produtos', 'Prazo de sete dias.'),
          item('DEVOLUCAO DO PRODUTO', ''),
          item('Zebra', 'prazo'),
        ])
      )
    ).toEqual(['0-1']);
  });

  it('never turns many alike pieces into a knot', () => {
    const many = Array.from({ length: 120 }, (_, index) =>
      item(
        `Topic ${index % 10} guide`,
        `subject${index % 10} word${index % 10}`
      )
    );
    const links = relateItems(many);
    expect(links.length).toBeGreaterThan(0);
    expect(links.length).toBeLessThanOrEqual(120 * 0.9);
    many.forEach((_, index) => {
      expect(relatedTo(links, index).length).toBeLessThanOrEqual(3);
    });
  });

  it('lists what is linked to a piece, the closest first', () => {
    const links = [
      { a: 0, b: 1, strength: 0.2 },
      { a: 2, b: 0, strength: 0.9 },
      { a: 1, b: 2, strength: 0.5 },
    ];
    expect(relatedTo(links, 0)).toEqual([2, 1]);
  });
});
