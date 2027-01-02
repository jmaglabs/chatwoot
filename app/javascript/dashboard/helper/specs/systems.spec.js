import {
  DEFAULT_SYSTEMS,
  SYSTEMS,
  SYSTEM_CHOOSER_ROUTE,
  SYSTEM_NAMES,
  displaySystem,
  isSharedScreen,
  lastSystem,
  rememberSystem,
  requiredSystem,
  routeSystem,
  systemHomePath,
  userSystems,
} from '../systems';

const BOTH = [SYSTEMS.CHAT, SYSTEMS.SOCIAL];
const ALL = [SYSTEMS.CHAT, SYSTEMS.SOCIAL, SYSTEMS.LINKS];

const userWith = systems => ({ id: 7, accounts: [{ id: 1, systems }] });

const conversation = {
  name: 'inbox_conversation',
  path: '/app/accounts/1/conversations/12',
  params: { accountId: '1' },
  meta: {},
};
const posts = {
  name: 'social_posts',
  path: '/app/accounts/1/social/posts',
  params: { accountId: '1' },
  meta: { system: SYSTEMS.SOCIAL },
};
const links = {
  name: 'short_links',
  path: '/app/accounts/1/short-links',
  params: { accountId: '1' },
  meta: { system: SYSTEMS.LINKS },
};
const hub = name => ({
  name: 'nav_hub',
  path: `/app/accounts/1/hub/${name}`,
  params: { accountId: '1', hub: name },
  meta: {},
});
const chooser = {
  name: SYSTEM_CHOOSER_ROUTE,
  path: '/app/accounts/1/systems',
  params: { accountId: '1' },
  meta: {},
};
const profile = {
  name: 'profile_settings_index',
  path: '/app/accounts/1/profile/settings',
  params: { accountId: '1' },
  meta: {},
};
const agentsSettings = {
  name: 'agent_list',
  path: '/app/accounts/1/settings/agents/list',
  params: { accountId: '1' },
  meta: {},
};

describe('systems of a person', () => {
  it('offers the Chat, then the social media, then the short links', () => {
    expect(SYSTEM_NAMES).toEqual(ALL);
  });

  it('starts a person with the systems every installation has', () => {
    expect(DEFAULT_SYSTEMS).toEqual(BOTH);
  });

  it('reads the systems of the account in the address', () => {
    const user = {
      accounts: [
        { id: 1, systems: ['social'] },
        { id: 2, systems: ['chat'] },
      ],
    };
    expect(userSystems(user, 1)).toEqual(['social']);
    expect(userSystems(user, '2')).toEqual(['chat']);
  });

  it('keeps the order of the choice and drops names it does not know', () => {
    expect(
      userSystems(userWith(['links', 'other', 'social', 'chat']), 1)
    ).toEqual(ALL);
    expect(userSystems(userWith(['links', 'chat']), 1)).toEqual([
      'chat',
      'links',
    ]);
  });

  it('counts a session without the list as the systems every installation has', () => {
    expect(userSystems(undefined, 1)).toEqual(BOTH);
    expect(userSystems({ accounts: [{ id: 1 }] }, 1)).toEqual(BOTH);
    expect(userSystems(userWith(['chat']), 99)).toEqual(BOTH);
    expect(userSystems({ accounts: null }, 1)).toEqual(BOTH);
  });

  it('takes an empty list for someone with no system at all', () => {
    expect(userSystems(userWith([]), 1)).toEqual([]);
    expect(userSystems(userWith(['other']), 1)).toEqual([]);
  });

  it('never hands out the list of names itself', () => {
    userSystems(undefined, 1).pop();
    expect(DEFAULT_SYSTEMS).toEqual(BOTH);
  });
});

describe('system of a screen', () => {
  it('is the Chat unless the route says another one', () => {
    expect(routeSystem(conversation)).toBe(SYSTEMS.CHAT);
    expect(routeSystem(posts)).toBe(SYSTEMS.SOCIAL);
    expect(routeSystem(links)).toBe(SYSTEMS.LINKS);
    expect(routeSystem(undefined)).toBe(SYSTEMS.CHAT);
  });

  it('gives the social hub to the social media and the others to the Chat', () => {
    expect(routeSystem(hub('social'))).toBe(SYSTEMS.SOCIAL);
    expect(routeSystem(hub('crm'))).toBe(SYSTEMS.CHAT);
    expect(routeSystem(hub('settings'))).toBe(SYSTEMS.CHAT);
  });

  it('asks for no system on the choice and on the own profile', () => {
    expect(requiredSystem(chooser)).toBeNull();
    expect(requiredSystem(profile)).toBeNull();
    expect(requiredSystem(conversation)).toBe(SYSTEMS.CHAT);
    expect(requiredSystem(posts)).toBe(SYSTEMS.SOCIAL);
    expect(requiredSystem(links)).toBe(SYSTEMS.LINKS);
    expect(requiredSystem(agentsSettings)).toBe(SYSTEMS.CHAT);
    expect(requiredSystem(hub('settings'))).toBe(SYSTEMS.CHAT);
  });

  it('knows the screens reached from every system', () => {
    [chooser, profile, agentsSettings, hub('settings')].forEach(route =>
      expect(isSharedScreen(route)).toBe(true)
    );
    [conversation, posts, links, hub('social'), hub('crm'), undefined].forEach(
      route => expect(isSharedScreen(route)).toBe(false)
    );
  });

  it('does not take another address that ends in settings for a shared screen', () => {
    expect(
      isSharedScreen({
        name: 'x',
        path: '/app/accounts/1/contacts/settings',
        params: {},
      })
    ).toBe(false);
  });
});

describe('menu on the screen', () => {
  it('is the one of the system of the screen', () => {
    expect(displaySystem(conversation, BOTH, SYSTEMS.SOCIAL)).toBe('chat');
    expect(displaySystem(posts, BOTH, SYSTEMS.CHAT)).toBe('social');
    expect(displaySystem(links, ALL, SYSTEMS.CHAT)).toBe('links');
  });

  it('stays the last one used on settings and on the profile', () => {
    expect(displaySystem(profile, BOTH, SYSTEMS.SOCIAL)).toBe('social');
    expect(displaySystem(agentsSettings, BOTH, SYSTEMS.SOCIAL)).toBe('social');
    expect(displaySystem(profile, BOTH, SYSTEMS.CHAT)).toBe('chat');
    expect(displaySystem(agentsSettings, ALL, SYSTEMS.LINKS)).toBe('links');
  });

  it('falls back to the first system the person has', () => {
    expect(displaySystem(profile, BOTH, null)).toBe('chat');
    expect(displaySystem(profile, ['social'], null)).toBe('social');
    expect(displaySystem(profile, ['social'], SYSTEMS.CHAT)).toBe('social');
    expect(displaySystem(conversation, ['social'], null)).toBe('social');
    expect(displaySystem(links, BOTH, null)).toBe('chat');
  });

  it('is none for someone with no system', () => {
    expect(displaySystem(profile, [], SYSTEMS.CHAT)).toBeUndefined();
  });
});

describe('home of a system', () => {
  it('is the conversations, the social hub or the list of links', () => {
    expect(systemHomePath(SYSTEMS.CHAT, 3)).toBe('accounts/3/dashboard');
    expect(systemHomePath(SYSTEMS.SOCIAL, 3)).toBe('accounts/3/hub/social');
    expect(systemHomePath(SYSTEMS.LINKS, 3)).toBe('accounts/3/short-links');
    expect(systemHomePath('unknown', 3)).toBe('accounts/3/dashboard');
  });
});

describe('last system of the tab', () => {
  beforeEach(() => window.sessionStorage.clear());

  it('remembers the system of the screen per account and person', () => {
    rememberSystem(posts, 7);
    expect(lastSystem('1', 7)).toBe('social');
    expect(lastSystem('2', 7)).toBeNull();
    expect(lastSystem('1', 8)).toBeNull();

    rememberSystem(conversation, 7);
    expect(lastSystem(1, 7)).toBe('chat');

    rememberSystem(links, 7);
    expect(lastSystem(1, 7)).toBe('links');
  });

  it('keeps it across settings, the profile and the choice', () => {
    rememberSystem(posts, 7);
    [profile, agentsSettings, hub('settings'), chooser].forEach(route =>
      rememberSystem(route, 7)
    );
    expect(lastSystem('1', 7)).toBe('social');
  });

  it('remembers nothing without an account or a person', () => {
    rememberSystem({ ...posts, params: {} }, 7);
    rememberSystem(posts, undefined);
    rememberSystem(undefined, 7);
    expect(window.sessionStorage.length).toBe(0);
  });

  it('ignores a value it does not know', () => {
    window.sessionStorage.setItem('cw_system:1:7', 'other');
    expect(lastSystem('1', 7)).toBeNull();
  });

  it('works without the storage of the browser', () => {
    const getItem = vi
      .spyOn(Storage.prototype, 'getItem')
      .mockImplementation(() => {
        throw new Error('blocked');
      });
    const setItem = vi
      .spyOn(Storage.prototype, 'setItem')
      .mockImplementation(() => {
        throw new Error('blocked');
      });

    expect(lastSystem('1', 7)).toBeNull();
    expect(() => rememberSystem(posts, 7)).not.toThrow();

    getItem.mockRestore();
    setItem.mockRestore();
  });
});
