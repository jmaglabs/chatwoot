import {
  arrangeSections,
  buildLayout,
  completeOrder,
  hasOtherScreens,
  upgradeLayout,
} from '../sidebarLayout';

const section = (name, items) => ({
  name,
  label: name,
  items: items.map(item => ({ name: item, label: item })),
});
const SECTIONS = [
  section('service', ['Chats', 'Calls', 'Mail']),
  section('crm', ['Funnels', 'Contacts']),
];
const names = list => list.map(({ name }) => name);

describe('completeOrder', () => {
  it('puts a new name after the one it follows by default', () => {
    expect(completeOrder(['a', 'b', 'new', 'c'], ['c', 'b', 'a'])).toEqual([
      'c',
      'b',
      'new',
      'a',
    ]);
    expect(completeOrder(['new', 'a'], ['a'])).toEqual(['new', 'a']);
  });
});

describe('arrangeSections', () => {
  it.each([undefined, null, {}])('keeps the default with %s saved', layout => {
    const arranged = arrangeSections(SECTIONS, layout);
    expect(names(arranged)).toEqual(['service', 'crm']);
    expect(names(arranged[0].items)).toEqual(['Chats', 'Calls', 'Mail']);
    expect(arranged.every(({ isShown }) => isShown)).toBe(true);
  });

  it('applies the order and marks what is hidden', () => {
    const arranged = arrangeSections(SECTIONS, {
      sections: ['crm', 'service'],
      items: { service: ['Mail', 'Chats', 'Calls'] },
      hidden_sections: ['crm'],
      hidden_items: ['Calls'],
    });
    expect(names(arranged)).toEqual(['crm', 'service']);
    expect(arranged.map(({ isShown }) => isShown)).toEqual([false, true]);
    expect(names(arranged[1].items)).toEqual(['Mail', 'Chats', 'Calls']);
    expect(arranged[1].items.map(({ isShown }) => isShown)).toEqual([
      true,
      true,
      false,
    ]);
  });
});

describe('upgradeLayout', () => {
  it('keeps hidden the item that used to be a section', () => {
    expect(
      upgradeLayout({
        hidden_sections: ['google_business', 'crm'],
        hidden_items: ['Calls'],
      })
    ).toEqual({
      hidden_sections: ['crm'],
      hidden_items: ['Calls', 'Google Reviews'],
    });
  });

  it.each([undefined, null, {}, { hidden_sections: ['crm'] }])(
    'leaves %j as it is',
    layout => {
      expect(upgradeLayout(layout)).toBe(layout);
    }
  );
});

describe('hasOtherScreens', () => {
  it.each([
    [undefined, false],
    [null, false],
    [{}, false],
    [{ sections: ['crm'], items: { crm: ['Contacts'] } }, false],
    [{ hidden_sections: ['crm'], hidden_items: ['Calls'] }, false],
    [{ sections: ['social', 'crm'] }, true],
    [{ items: { social: [] } }, true],
    [{ items: { crm: ['Leads'] } }, true],
    [{ hidden_sections: ['social'] }, true],
    [{ hidden_items: ['Stories'] }, true],
  ])('with %j saved says %s', (layout, expected) => {
    expect(hasOtherScreens(SECTIONS, layout)).toBe(expected);
  });
});

describe('buildLayout', () => {
  it('gives back the same arrangement when read again', () => {
    const [service, crm] = arrangeSections(SECTIONS);
    service.items.reverse();
    service.items[0].isShown = false;
    crm.isShown = false;
    const layout = buildLayout([crm, service]);
    expect(layout).toEqual({
      sections: ['crm', 'service'],
      items: {
        crm: ['Funnels', 'Contacts'],
        service: ['Mail', 'Calls', 'Chats'],
      },
      hidden_sections: ['crm'],
      hidden_items: ['Mail'],
    });
    expect(arrangeSections(SECTIONS, layout)).toEqual([crm, service]);
  });

  // The settings are of the person, not of the account: one account may have
  // screens that another one does not.
  it('keeps what this account does not show', () => {
    const layout = buildLayout(
      [section('crm', ['Contacts', 'Funnels'])].map(entry => ({
        ...entry,
        isShown: true,
        items: entry.items.map(item => ({ ...item, isShown: true })),
      })),
      {
        sections: ['ai', 'crm'],
        items: { ai: ['Agents'], crm: ['Funnels', 'Leads', 'Contacts'] },
        hidden_sections: ['ai'],
        hidden_items: ['Leads', 'Contacts'],
      }
    );
    expect(layout).toEqual({
      sections: ['ai', 'crm'],
      items: { ai: ['Agents'], crm: ['Contacts', 'Leads', 'Funnels'] },
      hidden_sections: ['ai'],
      hidden_items: ['Leads'],
    });
  });
});
