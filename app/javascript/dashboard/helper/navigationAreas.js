// The areas of the side menu of the Chat system, in the order of the product.
// The rail shows the icon and the name of each one; the panel shows only the
// screens of the open area. A new screen joins an area as an item (Sidebar.vue)
// or as a tab of an item (screenTabs.js); each area has a hub page ("See all")
// of the same name. Social networks and Google Business are another system
// (helper/systems.js), with a menu of their own and the `social` hub as home.
export const NAVIGATION_AREAS = [
  { name: 'service', icon: 'i-lucide-headset' },
  { name: 'crm', icon: 'i-lucide-handshake' },
  { name: 'marketing', icon: 'i-lucide-megaphone' },
  { name: 'ai', icon: 'i-lucide-bot' },
  { name: 'analysis', icon: 'i-lucide-chart-spline' },
];

// The screens under a list of entries: the entries that open something.
export const screensOf = entries =>
  entries.flatMap(entry =>
    entry.children ? screensOf(entry.children) : [entry]
  );

const findByPath = (entries, route, resolvePath) =>
  entries.find(({ to }) => to && resolvePath(to) === route.path);

const findByName = (entries, route) => {
  const listed = entries.filter(({ activeOn }) =>
    activeOn?.includes(route.name)
  );
  // Labels, teams and segments share a route name: the params tell them apart.
  return (
    listed.find(({ to }) =>
      Object.entries(to?.params || {}).every(
        ([key, value]) => String(value) === String(route.params?.[key])
      )
    ) ?? listed[0]
  );
};

const findByPrefix = (entries, route, resolvePath) =>
  entries.find(({ to }) => to && route.path.startsWith(`${resolvePath(to)}/`));

// The entry lit on a route. Our routes are not always nested correctly, so
// RouterLink alone cannot tell: the same address wins, then the route names
// the entry declares, then an address under it.
export const findActiveEntry = (entries, route, resolvePath) =>
  findByPath(entries, route, resolvePath) ??
  findByName(entries, route) ??
  findByPrefix(entries, route, resolvePath);

const withGroups = entries =>
  entries.flatMap(entry =>
    entry.children ? [entry, ...withGroups(entry.children)] : [entry]
  );

// The area a route belongs to, by the same order of certainty over all areas.
// A group counts by itself: its lists (labels, teams) may still be loading.
export const findAreaOf = (areas, route, resolvePath) => {
  const hasMatch = find => area =>
    Boolean(find(withGroups(area.items), route, resolvePath));

  return (
    areas.find(hasMatch(findByPath)) ??
    areas.find(hasMatch(findByName)) ??
    areas.find(hasMatch(findByPrefix))
  );
};

// What an area may reopen on: `screens` are the entries of the menu, `tabs` the
// screens inside one of them and `cards` the ones only its hub page lists. A
// detail page (a contact, a post) gives the list it belongs to, so an area
// never reopens on something deleted meanwhile.
export const screenToReopen = (
  { screens, tabs, cards },
  route,
  resolvePath
) => {
  const open =
    findByPath([...screens, ...tabs, ...cards], route, resolvePath) ??
    findByName(tabs, route) ??
    findByName(
      screens.filter(({ isSeeAll }) => !isSeeAll),
      route
    ) ??
    findByName(cards, route) ??
    findByPrefix(screens, route, resolvePath);
  return open ? resolvePath(open.to) : null;
};
