import {
  initalizeRouter,
  router,
  validateAuthenticateRoutePermission,
} from './index';
import store from '../store'; // This import will be mocked
import { vi } from 'vitest';

// Mock the store module
vi.mock('../store', () => ({
  default: {
    getters: {
      isLoggedIn: false,
      getCurrentUser: {
        account_id: null,
        id: null,
        accounts: [],
      },
      'accounts/getAccount': () => ({}),
    },
    dispatch: vi.fn(() => Promise.resolve()),
  },
}));

describe('#validateAuthenticateRoutePermission', () => {
  let next;

  beforeEach(() => {
    next = vi.fn(); // Mock the next function
  });

  describe('when user is not logged in', () => {
    it('should redirect to login', () => {
      const to = { name: 'some-protected-route', params: { accountId: 1 } };

      // Mock the store to simulate user not logged in
      store.getters.isLoggedIn = false;

      // Mock window.location.assign
      const mockAssign = vi.fn();
      delete window.location;
      window.location = { assign: mockAssign };

      validateAuthenticateRoutePermission({ query: {}, ...to }, next);

      expect(mockAssign).toHaveBeenCalledWith('/app/login');
    });

    it('preserves Shopify App Pricing return parameters through login', () => {
      const to = {
        query: {
          plan_handle: 'growth',
          shop: 'store.myshopify.com',
        },
      };
      store.getters.isLoggedIn = false;
      const mockAssign = vi.fn();
      delete window.location;
      window.location = { assign: mockAssign };

      validateAuthenticateRoutePermission({ query: {}, ...to }, next);

      expect(mockAssign).toHaveBeenCalledWith(
        '/app/login?redirect_url=settings%2Fbilling%3Fplan_handle%3Dgrowth%26shop%3Dstore.myshopify.com'
      );
    });

    it('preserves the target account for a Shopify reinstall through login', () => {
      const to = {
        params: { accountId: 42 },
        query: { shop: 'store.myshopify.com' },
      };
      store.getters.isLoggedIn = false;
      const mockAssign = vi.fn();
      delete window.location;
      window.location = { assign: mockAssign };

      validateAuthenticateRoutePermission({ query: {}, ...to }, next);

      expect(mockAssign).toHaveBeenCalledWith(
        '/app/login?sso_account_id=42&redirect_url=settings%2Fbilling%3Fshop%3Dstore.myshopify.com'
      );
    });

    it('preserves the Shopify integration destination through login', () => {
      const to = {
        name: 'settings_integrations_shopify',
        params: { accountId: 42 },
      };
      store.getters.isLoggedIn = false;
      const mockAssign = vi.fn();
      delete window.location;
      window.location = { assign: mockAssign };

      validateAuthenticateRoutePermission({ query: {}, ...to }, next);

      expect(mockAssign).toHaveBeenCalledWith(
        '/app/login?sso_account_id=42&redirect_url=settings%2Fintegrations%2Fshopify'
      );
    });
  });

  describe('when user is logged in', () => {
    beforeEach(() => {
      // Mock the store's getter for a logged-in user
      store.getters.isLoggedIn = true;
      store.getters.getCurrentUser = {
        account_id: 1,
        id: 1,
        accounts: [
          {
            id: 1,
            role: 'agent',
            permissions: ['agent'],
            status: 'active',
          },
        ],
      };
    });

    describe('when route is not accessible to current user', () => {
      it('should redirect to dashboard', async () => {
        const to = {
          name: 'general_settings_index',
          params: { accountId: 1 },
          meta: { permissions: ['administrator'] },
        };

        await validateAuthenticateRoutePermission({ query: {}, ...to }, next);

        expect(next).toHaveBeenCalledWith('/app/accounts/1/dashboard');
      });
    });

    describe('when route is accessible to current user', () => {
      beforeEach(() => {
        // Adjust store getters to reflect the user has admin permissions
        store.getters.getCurrentUser = {
          account_id: 1,
          id: 1,
          accounts: [
            {
              id: 1,
              role: 'administrator',
              permissions: ['administrator'],
              status: 'active',
            },
          ],
        };
      });

      it('should go to the intended route', async () => {
        const to = {
          name: 'general_settings_index',
          params: { accountId: 1 },
          meta: { permissions: ['administrator'] },
        };

        await validateAuthenticateRoutePermission({ query: {}, ...to }, next);

        expect(next).toHaveBeenCalledWith();
      });

      it('allows the Instagram onboarding callback route without dropping its pending connection', async () => {
        store.getters.getCurrentUser.accounts[0].onboarding_step =
          'inbox_setup';
        const callback = router.resolve(
          '/app/accounts/1/onboarding/inbox-setup?connection_token=pending-instagram-connection'
        );

        await validateAuthenticateRoutePermission(callback, next);

        expect(callback.name).toBe('onboarding_inbox_setup');
        expect(next).toHaveBeenCalledWith();
        expect(callback.query.connection_token).toBe(
          'pending-instagram-connection'
        );
      });

      it('redirects a pending Shopify account to billing before onboarding', async () => {
        store.getters.getCurrentUser.accounts[0] = {
          ...store.getters.getCurrentUser.accounts[0],
          onboarding_step: 'account_details',
          billing_provider: 'shopify',
          shopify_integration: true,
          subscription_status: 'pending',
          shopify_shop_domain: 'store.myshopify.com',
        };
        const to = {
          name: 'general_settings_index',
          params: { accountId: 1 },
          meta: { permissions: ['administrator'] },
        };

        await validateAuthenticateRoutePermission({ query: {}, ...to }, next);

        expect(next).toHaveBeenCalledWith({
          path: '/app/accounts/1/settings/billing',
          query: {},
        });
      });

      it('preserves a Shopify pricing redirect for a pending account', async () => {
        store.getters.getCurrentUser.accounts[0] = {
          ...store.getters.getCurrentUser.accounts[0],
          billing_provider: 'shopify',
          shopify_integration: true,
          subscription_status: 'pending',
          shopify_shop_domain: 'store.myshopify.com',
        };
        const to = {
          query: {
            redirect_url:
              'settings/billing?plan_handle=growth&shop=store.myshopify.com',
          },
        };

        await validateAuthenticateRoutePermission({ query: {}, ...to }, next);

        expect(next).toHaveBeenCalledWith(
          '/app/accounts/1/settings/billing?plan_handle=growth&shop=store.myshopify.com'
        );
      });

      it('routes a Shopify pricing redirect to the account connected to that shop', async () => {
        store.getters.getCurrentUser.accounts.push({
          id: 2,
          role: 'administrator',
          permissions: ['administrator'],
          status: 'active',
          billing_provider: 'shopify',
          shopify_integration: true,
          subscription_status: 'pending',
          shopify_shop_domain: 'second-store.myshopify.com',
        });
        const to = {
          query: {
            redirect_url:
              'settings/billing?plan_handle=growth&shop=second-store.myshopify.com',
          },
        };

        await validateAuthenticateRoutePermission({ query: {}, ...to }, next);

        expect(next).toHaveBeenCalledWith(
          '/app/accounts/2/settings/billing?plan_handle=growth&shop=second-store.myshopify.com'
        );
      });

      it('does not route an unknown Shopify shop to the active account', async () => {
        store.getters.getCurrentUser.accounts[0] = {
          ...store.getters.getCurrentUser.accounts[0],
          shopify_shop_domain: 'first-store.myshopify.com',
        };
        const to = {
          query: {
            redirect_url:
              'settings/billing?plan_handle=growth&shop=unknown-store.myshopify.com',
          },
        };

        await validateAuthenticateRoutePermission({ query: {}, ...to }, next);

        expect(next).toHaveBeenCalledWith('/app/accounts/1/dashboard');
      });

      it('allows a pending Shopify account to stay on billing', async () => {
        store.getters.getCurrentUser.accounts[0] = {
          ...store.getters.getCurrentUser.accounts[0],
          onboarding_step: 'account_details',
          billing_provider: 'shopify',
          shopify_integration: true,
          subscription_status: 'pending',
        };
        const to = {
          name: 'billing_settings_index',
          params: { accountId: 1 },
          meta: { permissions: ['administrator'] },
        };

        await validateAuthenticateRoutePermission({ query: {}, ...to }, next);

        expect(next).toHaveBeenCalledWith();
      });

      it('routes an entitled Shopify account return to billing with its parameters', async () => {
        store.getters.getCurrentUser.accounts[0] = {
          ...store.getters.getCurrentUser.accounts[0],
          billing_provider: 'shopify',
          shopify_integration: true,
          subscription_status: 'active',
          shopify_shop_domain: 'store.myshopify.com',
        };
        const to = {
          params: {},
          query: {
            plan_handle: 'growth',
            shop: 'store.myshopify.com',
          },
        };

        await validateAuthenticateRoutePermission({ query: {}, ...to }, next);

        expect(next).toHaveBeenCalledWith(
          '/app/accounts/1/settings/billing?plan_handle=growth&shop=store.myshopify.com'
        );
      });

      it('routes raw Shopify return parameters to the matching account', async () => {
        store.getters.getCurrentUser.accounts.push({
          id: 2,
          role: 'administrator',
          permissions: ['administrator'],
          status: 'active',
          billing_provider: 'shopify',
          shopify_integration: true,
          subscription_status: 'active',
          shopify_shop_domain: 'second-store.myshopify.com',
        });
        const to = {
          params: {},
          query: {
            plan_handle: 'growth',
            shop: 'second-store.myshopify.com',
          },
        };

        await validateAuthenticateRoutePermission({ query: {}, ...to }, next);

        expect(next).toHaveBeenCalledWith(
          '/app/accounts/2/settings/billing?plan_handle=growth&shop=second-store.myshopify.com'
        );
      });

      it('does not use Shopify return parameters when the account gate is disabled', async () => {
        store.getters.getCurrentUser.accounts[0] = {
          ...store.getters.getCurrentUser.accounts[0],
          billing_provider: 'shopify',
          shopify_integration: false,
          subscription_status: 'active',
        };
        const to = {
          params: {},
          query: {
            plan_handle: 'growth',
            shop: 'store.myshopify.com',
          },
        };

        await validateAuthenticateRoutePermission({ query: {}, ...to }, next);

        expect(next).toHaveBeenCalledWith('/app/accounts/1/dashboard');
      });
    });

    describe('when continuing a Shopify install from an existing session', () => {
      const pendingInstallRedirect =
        'settings/integrations/shopify?shopify_pending_install=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';

      it('requires an explicit workspace choice', async () => {
        store.getters.getCurrentUser = {
          account_id: 1,
          id: 1,
          accounts: [
            { id: 1, role: 'agent', status: 'active' },
            { id: 2, role: 'administrator', status: 'active' },
          ],
        };
        const to = {
          query: { redirect_url: pendingInstallRedirect },
          params: {},
        };

        await validateAuthenticateRoutePermission({ query: {}, ...to }, next);

        expect(next).toHaveBeenCalledWith(
          `/app/shopify/select-account?${pendingInstallRedirect.split('?')[1]}`
        );
      });

      it('retains the token when no account can manage Shopify', async () => {
        const to = {
          query: { redirect_url: pendingInstallRedirect },
          params: {},
        };

        await validateAuthenticateRoutePermission({ query: {}, ...to }, next);

        expect(next).toHaveBeenCalledWith(
          `/app/shopify/select-account?${pendingInstallRedirect.split('?')[1]}`
        );
      });
    });

    describe('systems of the account', () => {
      const setPerson = (systems, account = {}) => {
        store.getters.getCurrentUser = {
          account_id: 1,
          id: 1,
          accounts: [
            {
              id: 1,
              role: 'agent',
              permissions: ['agent'],
              status: 'active',
              systems,
              ...account,
            },
          ],
        };
      };
      const administrator = {
        role: 'administrator',
        permissions: ['administrator'],
        crm_setup: 'done',
      };
      const arrive = (query = {}) =>
        validateAuthenticateRoutePermission({ query, params: {} }, next);
      const open = path =>
        validateAuthenticateRoutePermission(router.resolve(path), next);

      it('asks which system to open when the person arrives with no page in mind', async () => {
        setPerson(['chat', 'social']);

        await arrive();

        expect(next).toHaveBeenCalledWith('/app/accounts/1/systems');
        expect(router.resolve('/app/accounts/1/systems').name).toBe(
          'system_chooser'
        );
      });

      it('asks the same of a session from before the systems existed', async () => {
        setPerson(undefined);

        await arrive();

        expect(next).toHaveBeenCalledWith('/app/accounts/1/systems');
      });

      it('goes straight to the page asked for at the login', async () => {
        setPerson(['chat', 'social']);

        await arrive({ redirect_url: 'conversations/12' });

        expect(next).toHaveBeenCalledWith('/app/accounts/1/conversations/12');
      });

      it('opens the onboarding before the choice', async () => {
        setPerson(['chat', 'social'], {
          ...administrator,
          onboarding_step: 'account_details',
        });

        await arrive();

        expect(next).toHaveBeenCalledWith('/app/accounts/1/onboarding');
      });

      it('shows the choice to who has more than one system', async () => {
        setPerson(['chat', 'social']);

        await open('/app/accounts/1/systems');

        expect(next).toHaveBeenCalledWith();
      });

      it.each([
        ['chat', '/app/accounts/1/dashboard'],
        ['social', '/app/accounts/1/hub/social'],
      ])('skips the choice for who has only %s', async (system, home) => {
        setPerson([system]);

        await open('/app/accounts/1/systems');

        expect(next).toHaveBeenCalledWith(home);
      });

      it.each([
        '/app/accounts/1/dashboard',
        '/app/accounts/1/conversations/12',
        '/app/accounts/1/contacts',
        '/app/accounts/1/hub/crm',
        '/app/accounts/1/hub/settings',
        '/app/accounts/1/settings/general',
      ])('keeps who has no Chat out of %s', async path => {
        setPerson(['social'], administrator);

        await open(path);

        expect(next).toHaveBeenCalledWith('/app/accounts/1/hub/social');
      });

      it.each([
        '/app/accounts/1/hub/social',
        '/app/accounts/1/social/posts',
        '/app/accounts/1/instagram/comments',
        '/app/accounts/1/google-business/reviews',
        '/app/accounts/1/google-business/posts',
      ])('keeps who has no Social media out of %s', async path => {
        setPerson(['chat'], administrator);

        await open(path);

        expect(next).toHaveBeenCalledWith('/app/accounts/1/dashboard');
      });

      it.each([
        ['chat', '/app/accounts/1/conversations/12'],
        ['chat', '/app/accounts/1/hub/crm'],
        ['chat', '/app/accounts/1/settings/general'],
        ['chat', '/app/accounts/1/profile/settings'],
        ['social', '/app/accounts/1/hub/social'],
        ['social', '/app/accounts/1/social/posts'],
        ['social', '/app/accounts/1/instagram/comments'],
        ['social', '/app/accounts/1/google-business/reviews'],
        ['social', '/app/accounts/1/profile/settings'],
      ])('opens to who has only %s the page %s', async (system, path) => {
        setPerson([system], administrator);

        await open(path);

        expect(next).toHaveBeenCalledWith();
      });

      it.each([
        '/app/accounts/1/conversations/12',
        '/app/accounts/1/social/posts',
        '/app/accounts/1/hub/social',
        '/app/accounts/1/settings/general',
      ])(
        'opens %s directly to who has both, without the choice',
        async path => {
          setPerson(['chat', 'social'], administrator);

          await open(path);

          expect(next).toHaveBeenCalledWith();
        }
      );

      it('ends at the home of the social media when the role does not open the page', async () => {
        // An agent has no "Publicações": the usual fallback is the dashboard,
        // which then gives way to the home of the system the person has.
        setPerson(['social']);

        await open('/app/accounts/1/social/posts');
        expect(next).toHaveBeenLastCalledWith('/app/accounts/1/dashboard');

        await open('/app/accounts/1/dashboard');
        expect(next).toHaveBeenLastCalledWith('/app/accounts/1/hub/social');

        await open('/app/accounts/1/hub/social');
        expect(next).toHaveBeenLastCalledWith();
      });
    });

    describe('Configuração inicial', () => {
      const home = {
        name: 'home',
        params: { accountId: 1 },
        meta: { permissions: ['administrator', 'agent'] },
      };
      const setUser = (account = {}) => {
        store.getters.getCurrentUser = {
          account_id: 1,
          id: 1,
          accounts: [
            {
              id: 1,
              role: 'administrator',
              permissions: ['administrator'],
              status: 'active',
              crm_setup: 'pending',
              ...account,
            },
          ],
        };
      };

      beforeEach(() => window.localStorage.clear());

      it('opens the setup once when an administrator lands on a pending account', async () => {
        setUser();

        await validateAuthenticateRoutePermission({ query: {}, ...home }, next);
        expect(next).toHaveBeenLastCalledWith('/app/accounts/1/setup');

        await validateAuthenticateRoutePermission({ query: {}, ...home }, next);
        expect(next).toHaveBeenLastCalledWith();
        expect(router.resolve('/app/accounts/1/setup').name).toBe('crm_setup');
        expect(router.resolve('/app/accounts/1/setup/guide').name).toBe(
          'crm_setup_guide'
        );
      });

      it.each([
        ['an agent', { role: 'agent', permissions: ['agent'] }],
        ['a finished setup', { crm_setup: 'done' }],
        ['a skipped setup', { crm_setup: 'skipped' }],
        ['an account with AI agents', { crm_setup: 'not_needed' }],
        ['a suspended account', { status: 'suspended' }],
      ])('leaves %s alone', async (_label, account) => {
        setUser(account);

        await validateAuthenticateRoutePermission({ query: {}, ...home }, next);

        expect(next).not.toHaveBeenCalledWith('/app/accounts/1/setup');
      });

      it('never takes over a page the administrator asked for', async () => {
        setUser();
        const to = {
          name: 'general_settings_index',
          params: { accountId: 1 },
          meta: { permissions: ['administrator'] },
        };

        await validateAuthenticateRoutePermission({ query: {}, ...to }, next);

        expect(next).toHaveBeenCalledWith();
      });
    });
  });
});

describe('#initalizeRouter', () => {
  const KEY = 'cw_system:1:9';

  it('keeps with the tab the system of the last screen opened', () => {
    const beforeEachGuard = vi
      .spyOn(router, 'beforeEach')
      .mockImplementation(() => {});
    const afterEachHook = vi
      .spyOn(router, 'afterEach')
      .mockImplementation(() => {});
    store.getters.getCurrentUser = { id: 9, account_id: 1, accounts: [] };
    window.sessionStorage.clear();

    initalizeRouter();

    expect(store.dispatch).toHaveBeenCalledWith('setUser');
    expect(beforeEachGuard).toHaveBeenCalledTimes(1);
    const [remember] = afterEachHook.mock.calls[0];

    remember(router.resolve('/app/accounts/1/social/posts'));
    expect(window.sessionStorage.getItem(KEY)).toBe('social');

    // Settings, the profile and the choice belong to every system.
    [
      '/app/accounts/1/settings/general',
      '/app/accounts/1/profile/settings',
      '/app/accounts/1/hub/settings',
      '/app/accounts/1/systems',
    ].forEach(path => {
      remember(router.resolve(path));
      expect(window.sessionStorage.getItem(KEY)).toBe('social');
    });

    remember(router.resolve('/app/accounts/1/conversations/12'));
    expect(window.sessionStorage.getItem(KEY)).toBe('chat');

    remember(router.resolve('/app/accounts/1/hub/social'));
    expect(window.sessionStorage.getItem(KEY)).toBe('social');

    beforeEachGuard.mockRestore();
    afterEachHook.mockRestore();
    window.sessionStorage.clear();
  });
});
