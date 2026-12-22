import {
  calculateLastMessageScrollTop,
  calculateScrollTop,
} from '../scrollTopCalculationHelper';

describe('#calculateScrollTop', () => {
  it('returns calculated value of the scrollTop property', () => {
    class DOMElement {
      constructor(scrollHeight) {
        this.scrollHeight = scrollHeight;
      }
    }
    let count = 3;
    let relevantMessages = [];
    while (count > 0) {
      relevantMessages.push(new DOMElement(100));
      count -= 1;
    }
    expect(calculateScrollTop(1000, 300, relevantMessages)).toEqual(550);
  });
});

describe('#calculateLastMessageScrollTop', () => {
  const panel = { scrollHeight: 1000, clientHeight: 475 };

  it('goes to the end when the last message fits in the panel', () => {
    const at = height =>
      calculateLastMessageScrollTop(panel, 740, { scrollHeight: height });
    expect(at(60)).toBe(570);
    expect(at(145)).toBe(525);
  });

  it('keeps the start of a message taller than the panel in view', () => {
    expect(
      calculateLastMessageScrollTop(panel, 740, { scrollHeight: 600 })
    ).toBe(30);
  });

  it('goes to the end when there is no message', () => {
    expect(calculateLastMessageScrollTop(panel, 740, undefined)).toBe(630);
  });
});
