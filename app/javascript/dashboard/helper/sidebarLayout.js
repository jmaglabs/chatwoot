// How a person arranged the side menu, saved in their UI settings:
// { sections: [names], items: { [section]: [names] },
//   hidden_sections: [names], hidden_items: [names] }

/**
 * The saved order, plus what it does not know yet. A new name goes right after
 * the one it follows by default, not to the end. Saved names that are not on
 * the menu now (another account, a resource that is off) keep their place.
 */
export const completeOrder = (defaults, saved = []) => {
  const order = [...new Set(saved)];
  defaults.forEach((name, index) => {
    if (order.includes(name)) return;
    const before = index ? order.indexOf(defaults[index - 1]) : -1;
    order.splice(before + 1, 0, name);
  });
  return order;
};

const sortByOrder = (entries, saved) => {
  const order = completeOrder(
    entries.map(({ name }) => name),
    saved
  );
  return [...entries].sort(
    (a, b) => order.indexOf(a.name) - order.indexOf(b.name)
  );
};

// Google Business had a section of its own and is now one item of another one.
const FORMER_SECTIONS = { google_business: 'Google Reviews' };

/** A saved layout in today's names: a section that became an item stays hidden. */
export const upgradeLayout = layout => {
  const hidden = layout?.hidden_sections || [];
  const former = hidden.filter(name => name in FORMER_SECTIONS);
  if (!former.length) return layout;
  return {
    ...layout,
    hidden_sections: hidden.filter(name => !(name in FORMER_SECTIONS)),
    hidden_items: [
      ...new Set([
        ...(layout.hidden_items || []),
        ...former.map(name => FORMER_SECTIONS[name]),
      ]),
    ],
  };
};

/** Orders the sections and their items, and says which ones are hidden. */
export const arrangeSections = (sections, layout) => {
  const {
    sections: order,
    items = {},
    hidden_sections: hiddenSections = [],
    hidden_items: hiddenItems = [],
  } = layout || {};
  return sortByOrder(sections, order).map(section => ({
    ...section,
    isShown: !hiddenSections.includes(section.name),
    items: sortByOrder(section.items, items[section.name]).map(item => ({
      ...item,
      isShown: !hiddenItems.includes(item.name),
    })),
  }));
};

// Puts the names the person arranged in the places those names had, so the
// ones they could not see stay where they were.
const mergeOrder = (arranged, saved = []) => {
  const next = [...arranged];
  return completeOrder(arranged, saved).map(name =>
    arranged.includes(name) ? next.shift() : name
  );
};

const mergeHidden = (entries, saved = []) => [
  ...saved.filter(name => !entries.some(entry => entry.name === name)),
  ...entries.filter(({ isShown }) => !isShown).map(({ name }) => name),
];

/** Whether the saved layout talks about screens that are not in this list. */
export const hasOtherScreens = (sections, layout) => {
  const {
    sections: order = [],
    items = {},
    hidden_sections: hiddenSections = [],
    hidden_items: hiddenItems = [],
  } = layout || {};
  const known = new Set(
    sections.flatMap(section => [
      section.name,
      ...section.items.map(({ name }) => name),
    ])
  );
  return [
    ...order,
    ...Object.entries(items).flat(2),
    ...hiddenSections,
    ...hiddenItems,
  ].some(name => !known.has(name));
};

/** The layout to save after the person arranged these sections. */
export const buildLayout = (sections, layout) => {
  const saved = layout || {};
  return {
    sections: mergeOrder(
      sections.map(({ name }) => name),
      saved.sections
    ),
    items: {
      ...saved.items,
      ...Object.fromEntries(
        sections.map(({ name, items }) => [
          name,
          mergeOrder(
            items.map(item => item.name),
            saved.items?.[name]
          ),
        ])
      ),
    },
    hidden_sections: mergeHidden(sections, saved.hidden_sections),
    hidden_items: mergeHidden(
      sections.flatMap(({ items }) => items),
      saved.hidden_items
    ),
  };
};
