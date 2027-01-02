// The systems inside one login (AccountSystems on the server). Each one has its
// own home and menu, and an administrator opens them per person. No imports
// here: the login page reads the address of the choice from this file.
//
// The short links exist only in an installation that has an address for them:
// elsewhere the server leaves them out of every list it sends.
export const SYSTEMS = { CHAT: 'chat', SOCIAL: 'social', LINKS: 'links' };

// In the order they are offered.
export const SYSTEM_NAMES = [SYSTEMS.CHAT, SYSTEMS.SOCIAL, SYSTEMS.LINKS];

// The ones every installation has, and a new person starts with.
export const DEFAULT_SYSTEMS = [SYSTEMS.CHAT, SYSTEMS.SOCIAL];

export const SYSTEM_ICONS = {
  [SYSTEMS.CHAT]: 'i-lucide-messages-square',
  [SYSTEMS.SOCIAL]: 'i-lucide-share-2',
  [SYSTEMS.LINKS]: 'i-lucide-link',
};

// The page that asks which system to open, after every login.
export const SYSTEM_CHOOSER_ROUTE = 'system_chooser';
export const SYSTEM_CHOOSER_PATH = 'systems';

// First page of each system, after `accounts/:accountId/`.
const HOME_PATHS = {
  [SYSTEMS.CHAT]: 'dashboard',
  [SYSTEMS.SOCIAL]: 'hub/social',
  [SYSTEMS.LINKS]: 'short-links',
};

// The hub pages share one route (NAV_HUB_ROUTE of navigationHubs.js).
const HUB_ROUTE = 'nav_hub';
const SETTINGS_HUB = 'settings';

const SHARED_PATH = /\/accounts\/\d+\/(settings|profile)(\/|$)/;
const PROFILE_PATH = /\/accounts\/\d+\/profile(\/|$)/;

// The systems open to the person in the account, in the order of the choice.
// A session without the list (older payload) counts as the ones every
// installation has: the server is the one that refuses. An empty list is of
// someone with no system at all (theirs left the installation).
export const userSystems = (user, accountId) => {
  const accounts = Array.isArray(user?.accounts) ? user.accounts : [];
  const account = accounts.find(({ id }) => Number(id) === Number(accountId));
  if (!Array.isArray(account?.systems)) return [...DEFAULT_SYSTEMS];
  return SYSTEM_NAMES.filter(name => account.systems.includes(name));
};

// The system that has the screen in its menu. `route` is a resolved route.
export const routeSystem = route => {
  if (route?.name === HUB_ROUTE) {
    return route.params?.hub === SYSTEMS.SOCIAL ? SYSTEMS.SOCIAL : SYSTEMS.CHAT;
  }
  return route?.meta?.system || SYSTEMS.CHAT;
};

// The system a person needs to open the screen. null: it opens with any of
// them (the choice of the system and the person's own profile).
export const requiredSystem = route => {
  if (route?.name === SYSTEM_CHOOSER_ROUTE) return null;
  if (PROFILE_PATH.test(route?.path || '')) return null;
  return routeSystem(route);
};

// Settings and the profile are reached from every system: on them the menu of
// the system the person came from stays.
export const isSharedScreen = route =>
  route?.name === SYSTEM_CHOOSER_ROUTE ||
  (route?.name === HUB_ROUTE && route.params?.hub === SETTINGS_HUB) ||
  SHARED_PATH.test(route?.path || '');

// The system whose menu shows on a screen. `last`: the one used last in this
// browser tab.
export const displaySystem = (route, systems, last) => {
  const own = isSharedScreen(route) ? last : routeSystem(route);
  return systems.includes(own) ? own : systems[0];
};

export const systemHomePath = (system, accountId) =>
  `accounts/${accountId}/${HOME_PATHS[system] || HOME_PATHS[SYSTEMS.CHAT]}`;

// The last system lives in the tab (sessionStorage): two tabs may be in
// different systems, and a reload keeps each one where it was.
const storageKey = (accountId, userId) => `cw_system:${accountId}:${userId}`;

export const lastSystem = (accountId, userId) => {
  try {
    const saved = window.sessionStorage.getItem(storageKey(accountId, userId));
    return SYSTEM_NAMES.includes(saved) ? saved : null;
  } catch (error) {
    // Storage blocked by the browser: the menu falls back to the first system.
    return null;
  }
};

export const rememberSystem = (route, userId) => {
  const accountId = route?.params?.accountId;
  if (!accountId || !userId || isSharedScreen(route)) return;
  try {
    window.sessionStorage.setItem(
      storageKey(accountId, userId),
      routeSystem(route)
    );
  } catch (error) {
    // Nothing to remember without storage.
  }
};
