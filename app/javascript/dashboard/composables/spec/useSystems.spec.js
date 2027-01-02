import { reactive, ref } from 'vue';
import { useRoute } from 'vue-router';
import { useMapGetter } from 'dashboard/composables/store';
import { SYSTEM_CHOOSER_ROUTE } from 'dashboard/helper/systems';
import { useCurrentSystem, useSystems } from '../useSystems';

vi.mock('vue-router');
vi.mock('dashboard/composables/store');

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
  meta: { system: 'social' },
};
const links = {
  name: 'short_links',
  path: '/app/accounts/1/short-links',
  params: { accountId: '1' },
  meta: { system: 'links' },
};
const profile = {
  name: 'profile_settings_index',
  path: '/app/accounts/1/profile/settings',
  params: { accountId: '1' },
  meta: {},
};
const chooser = {
  name: SYSTEM_CHOOSER_ROUTE,
  path: '/app/accounts/1/systems',
  params: { accountId: '1' },
  meta: {},
};

describe('useSystems', () => {
  let user;

  const signIn = systems => {
    user = ref(userWith(systems));
    const getters = { getCurrentUser: user, getCurrentAccountId: ref(1) };
    useMapGetter.mockImplementation(name => getters[name]);
  };

  beforeEach(() => window.sessionStorage.clear());

  it('opens everything for who has the two systems', () => {
    signIn(['chat', 'social']);
    const { systems, hasChat, hasSocial, hasLinks, canSwitch, opens } =
      useSystems();

    expect(systems.value).toEqual(['chat', 'social']);
    expect(hasChat.value).toBe(true);
    expect(hasSocial.value).toBe(true);
    expect(hasLinks.value).toBe(false);
    expect(canSwitch.value).toBe(true);
    expect(opens(conversation)).toBe(true);
    expect(opens(posts)).toBe(true);
    expect(opens(links)).toBe(false);
  });

  it('opens the short links for who has them', () => {
    signIn(['links']);
    const { hasChat, hasLinks, canSwitch, opens } = useSystems();

    expect(hasLinks.value).toBe(true);
    expect(hasChat.value).toBe(false);
    expect(canSwitch.value).toBe(false);
    expect(opens(links)).toBe(true);
    expect(opens(conversation)).toBe(false);
    expect(opens(profile)).toBe(true);
  });

  it('opens nothing but the choice and the profile for who has no system', () => {
    signIn([]);
    const { systems, canSwitch, opens } = useSystems();

    expect(systems.value).toEqual([]);
    expect(canSwitch.value).toBe(false);
    expect(opens(conversation)).toBe(false);
    expect(opens(links)).toBe(false);
    expect(opens(chooser)).toBe(true);
  });

  it('closes the Chat for who only has the social media', () => {
    signIn(['social']);
    const { hasChat, hasSocial, hasSystem, canSwitch, opens } = useSystems();

    expect(hasChat.value).toBe(false);
    expect(hasSocial.value).toBe(true);
    expect(hasSystem('chat')).toBe(false);
    expect(canSwitch.value).toBe(false);
    expect(opens(conversation)).toBe(false);
    expect(opens(posts)).toBe(true);
    // The own profile and the choice ask for no system.
    expect(opens(profile)).toBe(true);
    expect(opens(chooser)).toBe(true);
  });

  it('follows a change made by an administrator', () => {
    signIn(['chat', 'social']);
    const { hasSocial, canSwitch } = useSystems();

    user.value = userWith(['chat']);

    expect(hasSocial.value).toBe(false);
    expect(canSwitch.value).toBe(false);
  });

  it('counts a session without the signed-in person as the systems every installation has', () => {
    useMapGetter.mockReturnValue(undefined);
    const { systems, opens } = useSystems();

    expect(systems.value).toEqual(['chat', 'social']);
    expect(opens(posts)).toBe(true);
    expect(opens(links)).toBe(false);
  });

  describe('useCurrentSystem', () => {
    let route;

    const open = (screen, systems = ['chat', 'social']) => {
      signIn(systems);
      route = reactive({ ...screen });
      useRoute.mockReturnValue(route);
      return useCurrentSystem();
    };

    it('is the system of the screen', () => {
      const { currentSystem, isChatSystem, isSocialSystem } =
        open(conversation);
      expect(currentSystem.value).toBe('chat');
      expect(isChatSystem.value).toBe(true);

      Object.assign(route, posts);

      expect(currentSystem.value).toBe('social');
      expect(isSocialSystem.value).toBe(true);
      expect(isChatSystem.value).toBe(false);
    });

    it('knows the short links system by its screens', () => {
      const { currentSystem, isLinksSystem, isChatSystem } = open(links, [
        'chat',
        'social',
        'links',
      ]);

      expect(currentSystem.value).toBe('links');
      expect(isLinksSystem.value).toBe(true);
      expect(isChatSystem.value).toBe(false);
    });

    it('has no system on the screen for who has none', () => {
      const { currentSystem, isChatSystem, isLinksSystem, options } = open(
        chooser,
        []
      );

      expect(currentSystem.value).toBeUndefined();
      expect(isChatSystem.value).toBe(false);
      expect(isLinksSystem.value).toBe(false);
      expect(options.value).toEqual([]);
    });

    it('keeps the last system of the tab on a shared screen', () => {
      window.sessionStorage.setItem('cw_system:1:7', 'social');
      const { currentSystem, lastUsedSystem } = open(profile);

      expect(lastUsedSystem.value).toBe('social');
      expect(currentSystem.value).toBe('social');
    });

    it('starts on the Chat on a shared screen of a new tab', () => {
      const { currentSystem, lastUsedSystem } = open(profile);

      expect(lastUsedSystem.value).toBeNull();
      expect(currentSystem.value).toBe('chat');
    });

    it('forgets a last system that was closed to the person', () => {
      window.sessionStorage.setItem('cw_system:1:7', 'chat');
      const { currentSystem, lastUsedSystem } = open(profile, ['social']);

      expect(lastUsedSystem.value).toBeNull();
      expect(currentSystem.value).toBe('social');
    });

    it('lists one way in per open system, with its home', () => {
      const { options, homeOf, canSwitch } = open(conversation);

      expect(canSwitch.value).toBe(true);
      expect(options.value).toEqual([
        {
          name: 'chat',
          key: 'CHAT',
          icon: 'i-lucide-messages-square',
          to: '/app/accounts/1/dashboard',
        },
        {
          name: 'social',
          key: 'SOCIAL',
          icon: 'i-lucide-share-2',
          to: '/app/accounts/1/hub/social',
        },
      ]);
      expect(homeOf('social')).toBe('/app/accounts/1/hub/social');
    });

    it('offers the short links last, with the list as their home', () => {
      const { options } = open(conversation, ['chat', 'social', 'links']);

      expect(options.value.map(option => option.name)).toEqual([
        'chat',
        'social',
        'links',
      ]);
      expect(options.value[2]).toEqual({
        name: 'links',
        key: 'LINKS',
        icon: 'i-lucide-link',
        to: '/app/accounts/1/short-links',
      });
    });

    it('offers only the system the person has', () => {
      const { options, canSwitch } = open(posts, ['social']);

      expect(canSwitch.value).toBe(false);
      expect(options.value.map(option => option.name)).toEqual(['social']);
    });

    it('points the switch to the choice of the account', () => {
      const { chooserRoute } = open(posts);

      expect(chooserRoute.value).toEqual({
        name: SYSTEM_CHOOSER_ROUTE,
        params: { accountId: '1' },
      });
    });

    it('survives a route without params', () => {
      signIn(['chat', 'social']);
      useRoute.mockReturnValue({ name: undefined, path: '/' });
      const { currentSystem, chooserRoute } = useCurrentSystem();

      expect(currentSystem.value).toBe('chat');
      expect(chooserRoute.value.params.accountId).toBeUndefined();
    });
  });
});
