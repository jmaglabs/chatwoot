import {
  getConversationDashboardRoute,
  isAConversationRoute,
  defaultRedirectPage,
  routeIsAccessibleFor,
  validateLoggedInRoutes,
  isAInboxViewRoute,
  systemRedirectPage,
} from '../routeHelpers';

describe('#routeIsAccessibleFor', () => {
  it('should return the correct access', () => {
    let route = { meta: { permissions: ['administrator'] } };
    expect(routeIsAccessibleFor(route, ['agent'])).toEqual(false);
    expect(routeIsAccessibleFor(route, ['administrator'])).toEqual(true);
  });
});

describe('#defaultRedirectPage', () => {
  const to = {
    params: { accountId: '2' },
    fullPath: '/app/accounts/2/dashboard',
    name: 'home',
  };

  it('should return dashboard route for users with conversation permissions', () => {
    const permissions = ['conversation_manage', 'agent'];
    expect(defaultRedirectPage(to, permissions)).toBe('accounts/2/dashboard');
  });

  it('should return contacts route for users with contact permissions', () => {
    const permissions = ['contact_view'];
    expect(defaultRedirectPage(to, permissions)).toBe('accounts/2/contacts');
  });

  it('should return reports route for users with report permissions', () => {
    const permissions = ['report_manage'];
    expect(defaultRedirectPage(to, permissions)).toBe(
      'accounts/2/reports/overview'
    );
  });

  it('should return portals route for users with portal permissions', () => {
    const permissions = ['knowledge_base_manage'];
    expect(defaultRedirectPage(to, permissions)).toBe('accounts/2/portals');
  });

  it('should return the AI agents for a role that only manages them', () => {
    const permissions = ['custom_role', 'ai_agent_manage'];
    expect(defaultRedirectPage(to, permissions)).toBe('accounts/2/ai-agents');
  });

  it('should return the profile for a custom role with no page of its own', () => {
    expect(defaultRedirectPage(to, ['custom_role'])).toBe(
      'accounts/2/profile/settings'
    );
    expect(defaultRedirectPage(to, ['custom_role', 'team_manage'])).toBe(
      'accounts/2/profile/settings'
    );
  });

  it('should return dashboard route for users with administrator role', () => {
    const permissions = ['administrator'];
    expect(defaultRedirectPage(to, permissions)).toBe('accounts/2/dashboard');
  });

  it('should return dashboard route for users with multiple permissions', () => {
    const permissions = [
      'contact_view',
      'custom_role',
      'conversation_manage',
      'agent',
      'administrator',
    ];
    expect(defaultRedirectPage(to, permissions)).toBe('accounts/2/dashboard');
  });
});

describe('#validateLoggedInRoutes', () => {
  describe('when account access is missing', () => {
    it('should return the login route', () => {
      expect(
        validateLoggedInRoutes({ params: { accountId: 1 } }, { accounts: [] })
      ).toEqual(`app/login`);
    });
  });
  describe('when account access is available', () => {
    describe('when account is suspended', () => {
      it('return suspended route', () => {
        expect(
          validateLoggedInRoutes(
            {
              name: 'conversations',
              params: { accountId: 1 },
              meta: { permissions: ['agent'] },
            },
            { accounts: [{ id: 1, role: 'agent', status: 'suspended' }] }
          )
        ).toEqual(`accounts/1/suspended`);
      });
    });
    describe('when account is active', () => {
      describe('when Shopify billing is required', () => {
        const shopifyAccount = {
          id: 1,
          role: 'administrator',
          permissions: ['administrator'],
          status: 'active',
          billing_provider: 'shopify',
          shopify_integration: true,
          subscription_status: 'pending',
        };

        it('redirects an administrator to billing', () => {
          expect(
            validateLoggedInRoutes(
              {
                name: 'conversations',
                params: { accountId: 1 },
                meta: { permissions: ['administrator'] },
              },
              { accounts: [shopifyAccount] }
            )
          ).toEqual('accounts/1/settings/billing');
        });

        it('allows the billing page', () => {
          expect(
            validateLoggedInRoutes(
              {
                name: 'billing_settings_index',
                params: { accountId: 1 },
                meta: { permissions: ['administrator'] },
              },
              { accounts: [shopifyAccount] }
            )
          ).toBeNull();
        });
      });

      describe('when route is accessible', () => {
        it('returns null (no action required)', () => {
          expect(
            validateLoggedInRoutes(
              {
                name: 'conversations',
                params: { accountId: 1 },
                meta: { permissions: ['agent'] },
              },
              {
                permissions: ['agent'],
                accounts: [
                  {
                    id: 1,
                    role: 'agent',
                    permissions: ['agent'],
                    status: 'active',
                  },
                ],
              }
            )
          ).toEqual(null);
        });
      });
      describe('when route is not accessible', () => {
        it('returns dashboard url', () => {
          expect(
            validateLoggedInRoutes(
              {
                name: 'billing',
                params: { accountId: 1 },
                meta: { permissions: ['administrator'] },
              },
              { accounts: [{ id: 1, role: 'agent', status: 'active' }] }
            )
          ).toEqual(`accounts/1/dashboard`);
        });
      });
      describe('when route is suspended route', () => {
        it('returns dashboard url', () => {
          expect(
            validateLoggedInRoutes(
              { name: 'account_suspended', params: { accountId: 1 } },
              { accounts: [{ id: 1, role: 'agent', status: 'active' }] }
            )
          ).toEqual(`accounts/1/dashboard`);
        });
      });

      describe('when the screen is of a system the person does not have', () => {
        const socialOnly = {
          accounts: [
            {
              id: 1,
              role: 'agent',
              permissions: ['agent'],
              status: 'active',
              systems: ['social'],
            },
          ],
        };

        it('returns the home of the system the person has', () => {
          expect(
            validateLoggedInRoutes(
              {
                name: 'conversations',
                path: '/app/accounts/1/conversations/12',
                params: { accountId: 1 },
                meta: { permissions: ['agent'] },
              },
              socialOnly
            )
          ).toEqual('accounts/1/hub/social');
        });

        it('leaves the screens of that system alone', () => {
          expect(
            validateLoggedInRoutes(
              {
                name: 'social_posts',
                path: '/app/accounts/1/social/posts',
                params: { accountId: 1 },
                meta: { permissions: ['agent'], system: 'social' },
              },
              socialOnly
            )
          ).toBeNull();
        });

        it('still shows a suspended account first', () => {
          expect(
            validateLoggedInRoutes(
              {
                name: 'conversations',
                params: { accountId: 1 },
                meta: { permissions: ['agent'] },
              },
              {
                accounts: [{ ...socialOnly.accounts[0], status: 'suspended' }],
              }
            )
          ).toEqual('accounts/1/suspended');
        });
      });
    });
  });
});

describe('#systemRedirectPage', () => {
  const person = systems => ({
    accounts: [{ id: 1, role: 'agent', status: 'active', systems }],
  });
  const chooser = { name: 'system_chooser', params: { accountId: '1' } };
  const chatScreen = {
    name: 'contacts_dashboard_index',
    path: '/app/accounts/1/contacts',
    params: { accountId: '1' },
    meta: { permissions: ['agent'] },
  };
  const socialScreen = {
    name: 'google_business_reviews',
    path: '/app/accounts/1/google-business/reviews',
    params: { accountId: '1' },
    meta: { permissions: ['agent'], system: 'social' },
  };
  const linksScreen = {
    name: 'short_links',
    path: '/app/accounts/1/short-links',
    params: { accountId: '1' },
    meta: { permissions: ['agent'], system: 'links' },
  };
  const hub = name => ({
    name: 'nav_hub',
    path: `/app/accounts/1/hub/${name}`,
    params: { accountId: '1', hub: name },
    meta: {},
  });

  it('shows the choice to who has more than one system', () => {
    expect(systemRedirectPage(chooser, person(['chat', 'social']))).toBeNull();
    expect(systemRedirectPage(chooser, person(['chat', 'links']))).toBeNull();
    // A session from before the systems existed counts as all of them.
    expect(systemRedirectPage(chooser, person(undefined))).toBeNull();
  });

  it('skips the choice for who has a single system', () => {
    expect(systemRedirectPage(chooser, person(['chat']))).toBe(
      'accounts/1/dashboard'
    );
    expect(systemRedirectPage(chooser, person(['social']))).toBe(
      'accounts/1/hub/social'
    );
    expect(systemRedirectPage(chooser, person(['links']))).toBe(
      'accounts/1/short-links'
    );
  });

  it('keeps every screen for who has both systems', () => {
    const both = person(['chat', 'social']);

    [chatScreen, socialScreen, hub('social'), hub('sales')].forEach(to => {
      expect(systemRedirectPage(to, both)).toBeNull();
    });
  });

  it('sends a person without Chat to the home of the social media', () => {
    const socialOnly = person(['social']);

    expect(systemRedirectPage(chatScreen, socialOnly)).toBe(
      'accounts/1/hub/social'
    );
    expect(systemRedirectPage(hub('sales'), socialOnly)).toBe(
      'accounts/1/hub/social'
    );
    expect(systemRedirectPage(hub('settings'), socialOnly)).toBe(
      'accounts/1/hub/social'
    );
    expect(systemRedirectPage(socialScreen, socialOnly)).toBeNull();
    expect(systemRedirectPage(hub('social'), socialOnly)).toBeNull();
  });

  it('sends a person without the social media to the conversations', () => {
    const chatOnly = person(['chat']);

    expect(systemRedirectPage(socialScreen, chatOnly)).toBe(
      'accounts/1/dashboard'
    );
    expect(systemRedirectPage(hub('social'), chatOnly)).toBe(
      'accounts/1/dashboard'
    );
    expect(systemRedirectPage(chatScreen, chatOnly)).toBeNull();
  });

  it('keeps the short links for who has them', () => {
    expect(systemRedirectPage(linksScreen, person(['links']))).toBeNull();
    expect(
      systemRedirectPage(linksScreen, person(['chat', 'social', 'links']))
    ).toBeNull();
    // A session without the list never counts the short links in.
    expect(systemRedirectPage(linksScreen, person(undefined))).toBe(
      'accounts/1/dashboard'
    );
    expect(systemRedirectPage(linksScreen, person(['social']))).toBe(
      'accounts/1/hub/social'
    );
  });

  it('sends a person with only the short links to their list', () => {
    const linksOnly = person(['links']);

    expect(systemRedirectPage(chatScreen, linksOnly)).toBe(
      'accounts/1/short-links'
    );
    expect(systemRedirectPage(socialScreen, linksOnly)).toBe(
      'accounts/1/short-links'
    );
    expect(systemRedirectPage(hub('settings'), linksOnly)).toBe(
      'accounts/1/short-links'
    );
  });

  it('keeps someone with no system on the choice, which says so', () => {
    const nobody = person([]);

    expect(systemRedirectPage(chooser, nobody)).toBeNull();
    [chatScreen, socialScreen, linksScreen, hub('settings')].forEach(to => {
      expect(systemRedirectPage(to, nobody)).toBe('accounts/1/systems');
    });
  });

  it('leaves the own profile open with any system', () => {
    const profile = {
      name: 'profile_settings_index',
      path: '/app/accounts/1/profile/settings',
      params: { accountId: '1' },
      meta: { permissions: ['agent'] },
    };

    expect(systemRedirectPage(profile, person(['social']))).toBeNull();
    expect(systemRedirectPage(profile, person(['chat']))).toBeNull();
    expect(systemRedirectPage(profile, person(['links']))).toBeNull();
  });

  it('reads the systems of the account on the address', () => {
    const user = {
      accounts: [
        { id: 1, role: 'agent', status: 'active', systems: ['social'] },
        { id: 2, role: 'agent', status: 'active', systems: ['chat'] },
      ],
    };

    expect(
      systemRedirectPage({ ...chatScreen, params: { accountId: '2' } }, user)
    ).toBeNull();
    expect(
      systemRedirectPage({ ...socialScreen, params: { accountId: '2' } }, user)
    ).toBe('accounts/2/dashboard');
  });
});

describe('isAConversationRoute', () => {
  it('returns true if conversation route name is provided', () => {
    expect(isAConversationRoute('inbox_conversation')).toBe(true);
    expect(isAConversationRoute('conversation_through_inbox')).toBe(true);
    expect(isAConversationRoute('conversations_through_label')).toBe(true);
    expect(isAConversationRoute('conversations_through_team')).toBe(true);
    expect(isAConversationRoute('dashboard')).toBe(false);
  });

  it('counts a phone call opened in "Ligações" as a conversation', () => {
    expect(isAConversationRoute('call_conversation')).toBe(true);
  });

  it('returns true if base conversation route name is provided and includeBase is true', () => {
    expect(isAConversationRoute('home', true)).toBe(true);
    expect(isAConversationRoute('conversation_mentions', true)).toBe(true);
    expect(isAConversationRoute('conversation_unattended', true)).toBe(true);
    expect(isAConversationRoute('conversation_whatsapp_window', true)).toBe(
      true
    );
    expect(isAConversationRoute('conversation_groups', true)).toBe(true);
    expect(isAConversationRoute('conversation_waiting', true)).toBe(true);
    expect(isAConversationRoute('inbox_dashboard', true)).toBe(true);
    expect(isAConversationRoute('label_conversations', true)).toBe(true);
    expect(isAConversationRoute('team_conversations', true)).toBe(true);
    expect(isAConversationRoute('folder_conversations', true)).toBe(true);
    expect(isAConversationRoute('conversation_participating', true)).toBe(true);
  });

  it('returns false if base conversation route name is provided and includeBase is false', () => {
    expect(isAConversationRoute('home', false)).toBe(false);
    expect(isAConversationRoute('conversation_mentions', false)).toBe(false);
    expect(isAConversationRoute('conversation_unattended', false)).toBe(false);
    expect(isAConversationRoute('inbox_dashboard', false)).toBe(false);
    expect(isAConversationRoute('label_conversations', false)).toBe(false);
    expect(isAConversationRoute('team_conversations', false)).toBe(false);
    expect(isAConversationRoute('folder_conversations', false)).toBe(false);
    expect(isAConversationRoute('conversation_participating', false)).toBe(
      false
    );
  });

  it('returns true if base conversation route name is provided and includeBase and includeExtended is true', () => {
    expect(isAConversationRoute('home', true, true)).toBe(true);
    expect(isAConversationRoute('conversation_mentions', true, true)).toBe(
      true
    );
    expect(isAConversationRoute('conversation_unattended', true, true)).toBe(
      true
    );
    expect(isAConversationRoute('inbox_dashboard', true, true)).toBe(true);
    expect(isAConversationRoute('label_conversations', true, true)).toBe(true);
    expect(isAConversationRoute('team_conversations', true, true)).toBe(true);
    expect(isAConversationRoute('folder_conversations', true, true)).toBe(true);
    expect(isAConversationRoute('conversation_participating', true, true)).toBe(
      true
    );
  });

  it('returns false if base conversation route name is not provided', () => {
    expect(isAConversationRoute('')).toBe(false);
  });
});

describe('getConversationDashboardRoute', () => {
  it('returns dashboard route for conversation', () => {
    expect(getConversationDashboardRoute('inbox_conversation')).toEqual('home');
    expect(
      getConversationDashboardRoute('conversation_through_mentions')
    ).toEqual('conversation_mentions');
    expect(
      getConversationDashboardRoute('conversation_through_unattended')
    ).toEqual('conversation_unattended');
    expect(
      getConversationDashboardRoute('conversation_through_whatsapp_window')
    ).toEqual('conversation_whatsapp_window');
    expect(
      getConversationDashboardRoute('conversation_through_groups')
    ).toEqual('conversation_groups');
    expect(
      getConversationDashboardRoute('conversation_through_waiting')
    ).toEqual('conversation_waiting');
    expect(getConversationDashboardRoute('call_conversation')).toEqual(
      'call_log'
    );
    expect(
      getConversationDashboardRoute('conversations_through_label')
    ).toEqual('label_conversations');
    expect(getConversationDashboardRoute('conversations_through_team')).toEqual(
      'team_conversations'
    );
    expect(
      getConversationDashboardRoute('conversations_through_folders')
    ).toEqual('folder_conversations');
    expect(
      getConversationDashboardRoute('conversation_through_participating')
    ).toEqual('conversation_participating');
    expect(getConversationDashboardRoute('conversation_through_inbox')).toEqual(
      'inbox_dashboard'
    );
    expect(getConversationDashboardRoute('non_existent_route')).toBeNull();
  });
});

describe('isAInboxViewRoute', () => {
  it('returns true if inbox view route name is provided', () => {
    expect(isAInboxViewRoute('inbox_view_conversation')).toBe(true);
    expect(isAInboxViewRoute('inbox_conversation')).toBe(false);
  });

  it('returns true if base inbox view route name is provided and includeBase is true', () => {
    expect(isAInboxViewRoute('inbox_view', true)).toBe(true);
  });

  it('returns false if base inbox view route name is provided and includeBase is false', () => {
    expect(isAInboxViewRoute('inbox_view')).toBe(false);
  });
});
