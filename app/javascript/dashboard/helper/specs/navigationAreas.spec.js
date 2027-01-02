import {
  NAVIGATION_AREAS,
  findActiveEntry,
  findAreaOf,
  screenToReopen,
  screensOf,
} from '../navigationAreas';
import { NAV_HUBS } from '../navigationHubs';
import en from '../../i18n/locale/en/navHub.json';
import ptBR from '../../i18n/locale/pt_BR/navHub.json';

const resolvePath = to => to.path;
const entry = (name, path, activeOn, extra = {}) => ({
  name,
  to: { path, params: extra.params },
  activeOn,
  ...extra,
});

const contacts = {
  name: 'Contacts',
  activeOn: ['contacts_by_label'],
  children: [
    entry('All', '/contacts', ['contacts_list', 'contact']),
    entry('Clients', '/contacts/labels/clients', ['contacts_by_label'], {
      params: { label: 'clients' },
    }),
    entry('Partners', '/contacts/labels/partners', ['contacts_by_label'], {
      params: { label: 'partners' },
    }),
  ],
};
const reminders = entry('Reminders', '/reminders', ['reminders']);
const seeAll = entry('See all', '/hub/crm', ['goals'], { isSeeAll: true });
const crm = {
  name: 'crm',
  items: [contacts, reminders, seeAll],
  screens: screensOf([contacts, reminders, seeAll]),
  tabs: [],
  cards: [entry('Goals', '/goals', ['goals'])],
};
const posts = entry('Posts', '/posts', ['posts', 'stories', 'story']);
const social = {
  name: 'social',
  items: [posts],
  screens: [posts],
  tabs: [
    entry('Posts', '/posts', ['post']),
    entry('Stories', '/stories', ['story']),
  ],
  cards: [],
};
const areas = [crm, social];
const at = (path, name, params) => ({ path, name, params });

describe('navigationAreas', () => {
  it('has five areas, each with a hub page, a name in both languages and an icon', () => {
    expect(NAVIGATION_AREAS.map(({ name }) => name)).toEqual([
      'service',
      'crm',
      'marketing',
      'ai',
      'analysis',
    ]);
    // The social networks are another system, with their hub as its home.
    expect(NAV_HUBS).toContain('social');
    NAVIGATION_AREAS.forEach(({ name, icon }) => {
      expect(NAV_HUBS).toContain(name);
      expect(icon).toBeTruthy();
      [en, ptBR].forEach(({ NAV_HUB }) =>
        expect(NAV_HUB.SIDEBAR[name.toUpperCase()]).toBeTruthy()
      );
    });
  });

  it('lights the entry of an address, then of a route name, then of a parent', () => {
    const active = route =>
      findActiveEntry(crm.screens, route, resolvePath)?.name;
    expect(active(at('/contacts/labels/partners', 'contacts_by_label'))).toBe(
      'Partners'
    );
    expect(
      active(
        at('/contacts/labels/partners/9', 'contacts_by_label', {
          label: 'partners',
        })
      )
    ).toBe('Partners');
    expect(active(at('/contacts/9', 'contact'))).toBe('All');
    expect(active(at('/reminders/3', 'unknown'))).toBe('Reminders');
    expect(active(at('/search', 'search'))).toBeUndefined();
  });

  it('finds the area of a screen, also while its lists are loading', () => {
    const areaOf = route => findAreaOf(areas, route, resolvePath)?.name;
    expect(areaOf(at('/stories/7', 'story'))).toBe('social');
    expect(areaOf(at('/goals', 'goals'))).toBe('crm');
    // A label that is not on the list yet.
    expect(
      areaOf(at('/contacts/labels/new', 'contacts_by_label', { label: 'new' }))
    ).toBe('crm');
    expect(areaOf(at('/search', 'search'))).toBeUndefined();
  });

  it('reopens a list, never the page of one record', () => {
    const reopen = (area, route) => screenToReopen(area, route, resolvePath);
    expect(reopen(crm, at('/reminders', 'reminders'))).toBe('/reminders');
    expect(reopen(crm, at('/contacts/9', 'contact'))).toBe('/contacts');
    expect(reopen(social, at('/stories/7', 'story'))).toBe('/stories');
    // A screen that only the hub page lists.
    expect(reopen(crm, at('/goals', 'goals'))).toBe('/goals');
    expect(reopen(crm, at('/search', 'search'))).toBeNull();
  });
});
