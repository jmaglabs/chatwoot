import { flushPromises, mount } from '@vue/test-utils';
import { createMemoryHistory, createRouter } from 'vue-router';
import { withFullI18n } from 'test-i18n';
import { usePolicy } from 'dashboard/composables/usePolicy';
import { dialerRequest } from 'dashboard/composables/useTwilioDialer';
import NavHub from '../NavHub.vue';
import en from '../../../../i18n/locale/en/navHub.json';
import systemsEn from '../../../../i18n/locale/en/accountSystems.json';
import overviewEn from '../../../../i18n/locale/en/socialOverview.json';

// Real messages: also proves navHub.json is picked up by the locale glob.
withFullI18n();

vi.mock('dashboard/composables/usePolicy');

const { role, inboxes, googleProfile, mySummary, systems } = vi.hoisted(() => ({
  role: { value: 'administrator' },
  inboxes: { value: [] },
  googleProfile: { value: false },
  mySummary: vi.fn(),
  systems: { value: ['chat', 'social'] },
}));
// The role, inboxes and systems of the mount: real refs, read when the hub is
// created.
vi.mock('dashboard/composables/store', async () => {
  const { ref } = await import('vue');
  const getters = {
    'inboxes/getInboxes': inboxes,
    'googleBusinessReviews/isAvailable': googleProfile,
    getCurrentAccountId: { value: 7 },
  };
  return {
    useMapGetter: name =>
      name === 'getCurrentUser'
        ? ref({ id: 3, accounts: [{ id: 7, systems: systems.value }] })
        : ref((getters[name] || role).value),
  };
});
vi.mock('dashboard/api/crmAiAudit', () => ({ default: { mySummary } }));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    accountScopedRoute: (name, params, query) => ({
      name,
      params: { accountId: 7, ...params },
      query: { ...query },
    }),
  }),
}));

const page = { template: '<div />' };
const adminOnly = { permissions: ['administrator'] };
const everyone = { permissions: ['administrator', 'agent'] };
// The screens of the Social media system say so, as the real routes do.
const social = meta => ({ ...meta, system: 'social' });

const buildRouter = () =>
  createRouter({
    history: createMemoryHistory(),
    routes: [
      {
        path: '/app/accounts/:accountId/dashboard',
        name: 'home',
        component: page,
      },
      {
        path: '/app/accounts/:accountId/hub/:hub',
        name: 'nav_hub',
        component: page,
      },
      ...[
        ['crm_ai_agents_index', 'ai-agents', adminOnly],
        ['crm_ai_routers_index', 'ai-routers', adminOnly],
        ['crm_ai_tools_index', 'ai-tools', adminOnly],
        ['settings_ai', 'settings/ai', adminOnly],
        ['crm_ai_knowledge', 'ai-knowledge', adminOnly],
        ['crm_ai_memory', 'ai-memory', adminOnly],
        [
          'crm_ai_activity',
          'ai-activity',
          { permissions: ['administrator', 'agent'] },
        ],
        ['crm_ai_runs', 'ai-runs', adminOnly],
        ['crm_ai_usage', 'ai-usage', adminOnly],
        ['crm_followups', 'followups', adminOnly],
        [
          'crm_followup_queue',
          'followups/queue',
          { permissions: ['administrator', 'agent'] },
        ],
        ['crm_alerts', 'alerts', { permissions: ['administrator', 'agent'] }],
        ['crm_ai_audit', 'ai-audit', adminOnly],
        ['crm_send_stop_settings', 'send-stop', adminOnly],
        ['bot_reports', 'bot-reports', adminOnly],
        ['crm_attendance', 'attendance', everyone],
        ['crm_goals', 'goals', everyone],
        ['call_log', 'calls', everyone],
        [
          'webmail_dashboard',
          'webmail',
          { ...everyone, featureFlag: 'webmail' },
        ],
        [
          'twilio_dialer',
          'dialer',
          { ...everyone, featureFlag: 'channel_twilio' },
        ],
        [
          'canned_list',
          'canned',
          { ...everyone, featureFlag: 'canned_responses' },
        ],
        ['macros_wrapper', 'macros', { ...everyone, featureFlag: 'macros' }],
        ['social_posts', 'posts', social(adminOnly)],
        ['social_stories', 'stories', social(adminOnly)],
        ['social_library', 'library', social(adminOnly)],
        ['instagram_comments', 'comments', social(everyone)],
        ['instagram_comment_automations', 'automations', social(adminOnly)],
        ['google_business_reviews', 'google/reviews', social(everyone)],
        ['google_business_posts', 'google/posts', social(adminOnly)],
        ['google_business_numbers', 'google/numbers', social(adminOnly)],
        ['google_business_details', 'google/details', social(adminOnly)],
        ['google_business_photos', 'google/photos', social(adminOnly)],
        ['system_chooser', 'systems', everyone],
        ['settings_inbox_new', 'settings/inboxes/new', adminOnly],
        ['settings_inbox_list', 'connections', adminOnly],
        ['settings_inbox_show', 'inboxes/:inboxId/:tab?', adminOnly],
        ['labels_list', 'labels', adminOnly],
        ['automation_list', 'automation', adminOnly],
        ['conversation_workflow_index', 'conversation-workflow', adminOnly],
        ['assignment_policy_index', 'assignment-policy', adminOnly],
        ['settings_templates', 'templates', adminOnly],
        ['profile_settings_index', 'profile', everyone],
        ['settings_integrations_webhook', 'webhook', adminOnly],
        ['meta_capi_settings', 'meta', adminOnly],
        ['google_ads_settings', 'google-ads', adminOnly],
        ['portals_index', 'portals/:navigationPath', adminOnly],
        [
          'settings_whatsapp_flows',
          'whatsapp-flows',
          { ...adminOnly, featureFlag: 'whatsapp_flows' },
        ],
        [
          'copilot_settings_index',
          'copilot',
          { ...adminOnly, featureFlag: 'captain_integration' },
        ],
      ].map(([name, path, meta]) => ({
        path: `/app/accounts/:accountId/${path}`,
        name,
        meta,
        component: page,
      })),
    ],
  });

const mountHub = async ({
  hub = 'ai',
  isAdmin = true,
  flags = [],
  shared = false,
  summaryFails = false,
  accountInboxes = [],
  hasGoogleProfile = false,
  personSystems = ['chat', 'social'],
} = {}) => {
  inboxes.value = accountInboxes;
  googleProfile.value = hasGoogleProfile;
  systems.value = personSystems;
  role.value = isAdmin ? 'administrator' : 'agent';
  mySummary.mockReset();
  if (summaryFails) mySummary.mockRejectedValue(new Error('offline'));
  else mySummary.mockResolvedValue({ data: { shared } });
  usePolicy.mockReturnValue({
    shouldShow: (flag, permissions, _installations, system) =>
      (!flag || flags.includes(flag)) &&
      (isAdmin || !permissions.length || permissions.includes('agent')) &&
      (!system || personSystems.includes(system)),
  });
  const router = buildRouter();
  await router.push(`/app/accounts/7/hub/${hub}`);
  await router.isReady();
  const wrapper = mount(NavHub, {
    global: {
      plugins: [router],
      stubs: {
        Icon: true,
        CrmPageLayout: {
          props: ['title', 'description'],
          template:
            '<main :data-hub-description="description"><h1>{{ title }}</h1><slot /></main>',
        },
        // The overview has its own spec: here, only where it is mounted and
        // what the hub hands to it.
        SocialOverview: {
          template: '<div data-social-overview><slot /></div>',
        },
      },
    },
  });
  await flushPromises();
  return wrapper;
};

describe('NavHub', () => {
  it('shows the hub title and its sections in order', async () => {
    const wrapper = await mountHub();
    expect(wrapper.find('h1').text()).toBe(en.NAV_HUB.AI.TITLE);
    const sections = wrapper
      .findAll('[data-hub-section]')
      .map(s => s.attributes('data-hub-section'));
    expect(sections).toEqual(['AI_BUILD', 'AI_WATCH']);
  });

  it('links each card to its account route', async () => {
    const wrapper = await mountHub();
    const hrefs = wrapper.findAll('a').map(a => a.attributes('href'));
    expect(hrefs).toContain('/app/accounts/7/ai-agents');
    expect(hrefs).toContain('/app/accounts/7/ai-knowledge');
    // Base and memory are one page now: one card only.
    expect(hrefs).not.toContain('/app/accounts/7/ai-memory');
    // Runs and costs are one page now: one card only.
    expect(hrefs).toContain('/app/accounts/7/ai-activity');
    expect(hrefs).not.toContain('/app/accounts/7/ai-runs');
    expect(hrefs).not.toContain('/app/accounts/7/ai-usage');
    expect(wrapper.text()).not.toContain('NAV_HUB.ITEMS.CASES');
    // The alerts are part of Atendimento now: no card of their own.
    expect(wrapper.text()).not.toContain('NAV_HUB.ITEMS.ALERTS');
    expect(hrefs).not.toContain('/app/accounts/7/crm/alerts');
  });

  it('hides cards of routes that are missing or not allowed', async () => {
    const wrapper = await mountHub({ isAdmin: false });
    const titles = wrapper.findAll('a').map(a => a.text());
    expect(titles.join(' ')).not.toContain(en.NAV_HUB.ITEMS.AI_AGENTS.TITLE);
    // agent_bots is not registered in this router: never a dead link.
    expect(titles.join(' ')).not.toContain(en.NAV_HUB.ITEMS.BOTS.TITLE);
    expect(wrapper.find('[data-hub-section="AI_BUILD"]').exists()).toBe(false);
  });

  it('tells who can open no screen of the group why, with a way back', async () => {
    const agent = await mountHub({ isAdmin: false });
    const empty = agent.find('[data-hub-empty]');
    expect(empty.exists()).toBe(true);
    expect(empty.text()).toContain(en.NAV_HUB.EMPTY.TEXT);
    expect(empty.find('a').attributes('href')).toBe(
      '/app/accounts/7/dashboard'
    );
    expect(empty.find('a').text()).toBe(en.NAV_HUB.EMPTY.BACK);
    const admin = await mountHub();
    expect(admin.find('[data-hub-empty]').exists()).toBe(false);
  });

  it('shows the audit card to an attendant only when the summary is shared', async () => {
    const linkTo = (w, href) =>
      w.findAll('a').find(a => a.attributes('href') === href);
    const auditHref = w =>
      Boolean(linkTo(w, '/app/accounts/7/ai-activity?aba=resumo'));
    // The administrator gets one card for usage and audit, on the first tab.
    const admin = await mountHub();
    const usage = linkTo(admin, '/app/accounts/7/ai-activity');
    expect(usage.text()).toContain(en.NAV_HUB.ITEMS.AI_ACTIVITY.TITLE);
    expect(auditHref(admin)).toBe(false);
    expect(mySummary).not.toHaveBeenCalled();
    const notShared = await mountHub({ isAdmin: false });
    expect(mySummary).toHaveBeenCalledWith({ check: true });
    expect(auditHref(notShared)).toBe(false);
    expect(notShared.find('[data-hub-empty]').exists()).toBe(true);
    const shared = await mountHub({ isAdmin: false, shared: true });
    expect(auditHref(shared)).toBe(true);
    // An attendant opens their own summary, under its own title.
    expect(
      linkTo(shared, '/app/accounts/7/ai-activity?aba=resumo').text()
    ).toContain(en.NAV_HUB.ITEMS.AI_AUDIT_MINE.TITLE);
    expect(
      linkTo(shared, '/app/accounts/7/ai-activity?aba=resumo').text()
    ).not.toContain(en.NAV_HUB.ITEMS.AI_ACTIVITY.TITLE);
    expect(shared.find('[data-hub-empty]').exists()).toBe(false);
    const failed = await mountHub({ isAdmin: false, summaryFails: true });
    expect(auditHref(failed)).toBe(false);
  });

  it.each([true, false])(
    'opens the goals from the CRM hub, the only way to them (admin: %s)',
    async isAdmin => {
      const wrapper = await mountHub({ hub: 'crm', isAdmin });
      expect(wrapper.text()).toContain(en.NAV_HUB.ITEMS.GOALS.TITLE);
      expect(
        wrapper.findAll('a').map(link => link.attributes('href'))
      ).toContain('/app/accounts/7/goals');
    }
  );

  it('opens Meta and Google Ads from the Marketing hub and keeps Settings without repeats', async () => {
    const pathsOf = wrapper =>
      wrapper.findAll('a').map(a => a.attributes('href').split('/').pop());
    const marketing = pathsOf(await mountHub({ hub: 'marketing' }));
    expect(marketing).toEqual(expect.arrayContaining(['meta', 'google-ads']));
    const crm = pathsOf(await mountHub({ hub: 'crm' }));
    expect(crm).not.toContain('meta');

    const settings = await mountHub({ hub: 'settings' });
    // Every other screen this router knows has its card in another menu.
    expect(pathsOf(settings)).toEqual([
      'profile',
      'connections',
      'templates',
      'webhook',
      'api-reference',
    ]);
    const flows = await mountHub({
      hub: 'settings',
      flags: ['whatsapp_flows'],
    });
    expect(pathsOf(flows)).toContain('whatsapp-flows');
    expect(settings.text()).toContain(en.NAV_HUB.SECTIONS.INTEGRATIONS);
    const agent = await mountHub({ hub: 'settings', isAdmin: false });
    expect(pathsOf(agent)).toEqual(['profile', 'api-reference']);
  });

  it('gathers marketing in its hub, only with what the person may open', async () => {
    const hrefsOf = wrapper =>
      wrapper.findAll('a').map(a => a.attributes('href'));
    const admin = await mountHub({ hub: 'marketing' });
    expect(admin.find('h1').text()).toBe(en.NAV_HUB.MARKETING.TITLE);
    expect(admin.text()).toContain(en.NAV_HUB.SECTIONS.MARKETING_ADS);
    expect(admin.text()).toContain(en.NAV_HUB.ITEMS.HELP_CENTER.DESCRIPTION);
    expect(hrefsOf(admin)).toEqual([
      '/app/accounts/7/meta',
      '/app/accounts/7/google-ads',
      '/app/accounts/7/portals/portals_articles_index',
    ]);
    const agent = await mountHub({ hub: 'marketing', isAdmin: false });
    // No card: only the way back home of the empty page.
    expect(hrefsOf(agent)).toEqual(['/app/accounts/7/dashboard']);
  });

  it('lists the follow-ups in the CRM hub, out of the AI hub', async () => {
    const titlesOf = wrapper =>
      wrapper
        .findAll('a')
        .map(a => a.text())
        .join(' ');
    const crm = await mountHub({ hub: 'crm' });
    expect(titlesOf(crm)).toContain(en.NAV_HUB.ITEMS.FOLLOWUPS.TITLE);
    expect(titlesOf(crm)).toContain(en.NAV_HUB.ITEMS.FOLLOWUP_QUEUE.TITLE);
    const ai = await mountHub();
    expect(titlesOf(ai)).not.toContain(en.NAV_HUB.ITEMS.FOLLOWUP_QUEUE.TITLE);
    // Agents get the queue only: the flows are for administrators.
    const agent = await mountHub({ hub: 'crm', isAdmin: false });
    const hrefs = agent.findAll('a').map(a => a.attributes('href'));
    expect(hrefs).toContain('/app/accounts/7/followups/queue');
    expect(hrefs).not.toContain('/app/accounts/7/followups');
  });

  describe('service hub', () => {
    const flags = ['webmail', 'channel_twilio', 'canned_responses', 'macros'];
    const voice = [{ id: 3, channel_type: 'Channel::TwilioVoice' }];
    const hrefsOf = (wrapper, section) =>
      wrapper
        .findAll(`[data-hub-section="${section}"] a`)
        .map(a => a.attributes('href').split('/').pop());

    const dialerOf = wrapper =>
      wrapper.find('[data-hub-section="SERVICE_DAY"] [aria-haspopup="dialog"]');

    it('shows the daily screens and the settings to an administrator', async () => {
      const wrapper = await mountHub({
        hub: 'service',
        flags,
        accountInboxes: voice,
      });
      expect(wrapper.find('h1').text()).toBe(en.NAV_HUB.SERVICE.TITLE);
      expect(hrefsOf(wrapper, 'SERVICE_DAY')).toEqual([
        'dashboard',
        'calls',
        'webmail',
      ]);
      // The Discador is a button: it opens a window over this page.
      await dialerOf(wrapper).trigger('click');
      expect(dialerRequest.value).toEqual({
        inboxId: null,
        number: '',
      });
      expect(hrefsOf(wrapper, 'SERVICE_SETUP')).toEqual([
        'canned',
        'macros',
        'labels',
        'automation',
        'conversation-workflow',
        'assignment-policy',
      ]);
    });

    it('shows an agent only quick replies and macros among the settings', async () => {
      const wrapper = await mountHub({ hub: 'service', isAdmin: false, flags });
      expect(hrefsOf(wrapper, 'SERVICE_SETUP')).toEqual(['canned', 'macros']);
    });

    it('shows the Discador only with a Twilio voice inbox and its resource', async () => {
      const noInbox = await mountHub({ hub: 'service', flags });
      expect(dialerOf(noInbox).exists()).toBe(false);
      const resourceOff = await mountHub({
        hub: 'service',
        accountInboxes: voice,
      });
      expect(dialerOf(resourceOff).exists()).toBe(false);
      // Every module off: only the screens without a resource are left.
      expect(hrefsOf(resourceOff, 'SERVICE_DAY')).toEqual([
        'dashboard',
        'calls',
      ]);
      expect(hrefsOf(resourceOff, 'SERVICE_SETUP')).not.toContain('macros');
    });
  });

  describe('social networks hub', () => {
    const flags = ['channel_instagram', 'channel_facebook'];
    const instagram = {
      id: 4,
      name: 'Loja',
      channel_type: 'Channel::Instagram',
      reads_comments: true,
    };
    const facebookPage = {
      id: 5,
      name: 'Loja Centro',
      channel_type: 'Channel::FacebookPage',
      reads_comments: true,
    };
    const { ITEMS } = en.NAV_HUB;
    const cardsOf = async options => {
      const wrapper = await mountHub({ hub: 'social', flags, ...options });
      return wrapper
        .findAll('section a')
        .map(a => [
          a.find('.text-n-slate-12').text(),
          a.attributes('href').replace('/app/accounts/7/', ''),
        ]);
    };
    const comments = [ITEMS.INSTAGRAM_COMMENTS.TITLE, 'comments'];
    const posts = [ITEMS.SOCIAL_POSTS.TITLE, 'posts'];
    const stories = [ITEMS.SOCIAL_STORIES.TITLE, 'stories'];
    const library = [ITEMS.SOCIAL_LIBRARY.TITLE, 'library'];
    const automations = [ITEMS.COMMENT_AUTOMATIONS.TITLE, 'automations'];

    it.each([
      ['Instagram and a Facebook Page', [instagram, facebookPage]],
      ['only a Facebook Page', [facebookPage]],
    ])(
      'has the posts, the stories, the comments, their automations and the library with %s, and nothing of Messenger',
      async (_, accountInboxes) => {
        expect(await cardsOf({ accountInboxes })).toEqual([
          posts,
          stories,
          comments,
          automations,
          library,
        ]);
      }
    );

    it('shows an agent only the comments', async () => {
      expect(
        await cardsOf({
          isAdmin: false,
          accountInboxes: [instagram, facebookPage],
        })
      ).toEqual([comments]);
    });

    it('has the Google Business pages with a connected profile', async () => {
      const google = [
        [ITEMS.GOOGLE_REVIEWS.TITLE, 'google/reviews'],
        [ITEMS.GOOGLE_POSTS.TITLE, 'google/posts'],
        [ITEMS.GOOGLE_NUMBERS.TITLE, 'google/numbers'],
        [ITEMS.GOOGLE_PROFILE.TITLE, 'google/details'],
        [ITEMS.GOOGLE_PHOTOS.TITLE, 'google/photos'],
      ];
      expect(await cardsOf({ hasGoogleProfile: true })).toEqual(google);
      expect(await cardsOf({ hasGoogleProfile: true, isAdmin: false })).toEqual(
        [google[0]]
      );
    });

    it('shows no card to a person without this system', async () => {
      expect(
        await cardsOf({
          accountInboxes: [instagram, facebookPage],
          hasGoogleProfile: true,
          personSystems: ['chat'],
        })
      ).toEqual([]);
    });

    describe('as the home of the system, with something connected', () => {
      const descriptionOf = wrapper =>
        wrapper.get('main').attributes('data-hub-description');
      const mountHome = options =>
        mountHub({
          hub: 'social',
          flags,
          accountInboxes: [instagram, facebookPage],
          ...options,
        });

      it('opens on the overview, under the line that says what it shows', async () => {
        const wrapper = await mountHome();

        expect(wrapper.find('[data-social-overview]').exists()).toBe(true);
        expect(wrapper.find('h1').text()).toBe(en.NAV_HUB.SOCIAL.TITLE);
        expect(descriptionOf(wrapper)).toBe(
          overviewEn.SOCIAL_OVERVIEW.DESCRIPTION
        );
      });

      it('keeps every screen one tap away, as shortcuts inside the overview', async () => {
        const wrapper = await mountHome({ hasGoogleProfile: true });
        const shortcuts = wrapper.get(
          '[data-social-overview] [data-hub-shortcuts]'
        );

        expect(shortcuts.get('h2').text()).toBe(
          overviewEn.SOCIAL_OVERVIEW.AREAS
        );
        expect(shortcuts.findAll('a')).toHaveLength(10);
        // What each screen is for stays at hand, as the hint of its shortcut.
        expect(
          shortcuts
            .get('a[href="/app/accounts/7/comments"]')
            .attributes('title')
        ).toBe(ITEMS.INSTAGRAM_COMMENTS.DESCRIPTION);
        // No second list of the same screens under the overview.
        expect(wrapper.find('[data-hub-section]').exists()).toBe(false);
      });

      it('is the home of this system only, and only with something to show', async () => {
        const otherGroup = await mountHub();
        expect(otherGroup.find('[data-social-overview]').exists()).toBe(false);
        expect(otherGroup.find('[data-hub-shortcuts]').exists()).toBe(false);
        expect(descriptionOf(otherGroup)).toBe(en.NAV_HUB.AI.DESCRIPTION);

        const nothingConnected = await mountHub({ hub: 'social', flags });
        expect(nothingConnected.find('[data-social-overview]').exists()).toBe(
          false
        );
        expect(descriptionOf(nothingConnected)).toBe(
          en.NAV_HUB.SOCIAL.DESCRIPTION
        );
      });
    });

    describe('as the home of the system, with nothing connected', () => {
      const { SOCIAL_HOME } = systemsEn.ACCOUNT_SYSTEMS;
      const linksOf = wrapper =>
        wrapper
          .findAll('[data-hub-empty-link]')
          .map(link => [
            link.attributes('data-hub-empty-link'),
            link.attributes('href'),
            link.text(),
          ]);
      const connect = [
        'connect',
        '/app/accounts/7/settings/inboxes/new',
        SOCIAL_HOME.CONNECT,
      ];
      const otherSystem = [
        'switch',
        '/app/accounts/7/systems',
        SOCIAL_HOME.SWITCH,
      ];

      it('tells an administrator what to connect, with the way there', async () => {
        const wrapper = await mountHub({ hub: 'social', flags });

        expect(wrapper.find('h1').text()).toBe(en.NAV_HUB.SOCIAL.TITLE);
        expect(wrapper.get('[data-hub-empty] p').text()).toBe(
          SOCIAL_HOME.EMPTY_ADMIN
        );
        expect(linksOf(wrapper)).toEqual([connect, otherSystem]);
      });

      it('tells an agent to ask an administrator, with the way to another system', async () => {
        const wrapper = await mountHub({
          hub: 'social',
          flags,
          isAdmin: false,
        });

        expect(wrapper.get('[data-hub-empty] p').text()).toBe(
          SOCIAL_HOME.EMPTY
        );
        expect(linksOf(wrapper)).toEqual([otherSystem]);
      });

      it('offers no other system to who has only this one', async () => {
        const wrapper = await mountHub({
          hub: 'social',
          flags,
          isAdmin: false,
          personSystems: ['social'],
        });

        expect(wrapper.get('[data-hub-empty] p').text()).toBe(
          SOCIAL_HOME.EMPTY
        );
        expect(linksOf(wrapper)).toEqual([]);
      });

      it('gives way to the cards as soon as something is connected', async () => {
        const wrapper = await mountHub({
          hub: 'social',
          flags,
          accountInboxes: [instagram],
        });

        expect(wrapper.find('[data-hub-empty]').exists()).toBe(false);
      });
    });
  });

  it('lists the AI screens out of the sidebar as cards, for administrators only', async () => {
    const cardOf = (w, href) =>
      w.findAll('a').find(a => a.attributes('href') === href);
    const admin = await mountHub();
    [
      ['/app/accounts/7/ai-tools', en.NAV_HUB.ITEMS.AI_TOOLS],
      ['/app/accounts/7/ai-knowledge', en.NAV_HUB.ITEMS.AI_KNOWLEDGE],
      ['/app/accounts/7/ai-activity', en.NAV_HUB.ITEMS.AI_ACTIVITY],
      ['/app/accounts/7/settings/ai', en.NAV_HUB.ITEMS.AI_SETTINGS],
    ].forEach(([href, { TITLE, DESCRIPTION }]) => {
      const card = cardOf(admin, href);
      expect(card.text()).toContain(TITLE);
      expect(card.text()).toContain(DESCRIPTION);
    });
    const agent = await mountHub({ isAdmin: false });
    const hrefs = agent.findAll('a').map(a => a.attributes('href'));
    expect(hrefs).not.toContain('/app/accounts/7/ai-tools');
    expect(hrefs).not.toContain('/app/accounts/7/settings/ai');
  });

  it('respects feature flags of the target route', async () => {
    const off = await mountHub();
    expect(off.text()).not.toContain(en.NAV_HUB.ITEMS.COPILOT.TITLE);
    const on = await mountHub({ flags: ['captain_integration'] });
    expect(on.text()).toContain(en.NAV_HUB.ITEMS.COPILOT.TITLE);
  });

  it('opens a page outside the dashboard in a new tab', async () => {
    const wrapper = await mountHub({ hub: 'settings', isAdmin: false });
    const link = wrapper.find('a[href="/api-reference"]');
    expect(link.text()).toContain(en.NAV_HUB.ITEMS.API_REFERENCE.TITLE);
    expect(link.attributes('target')).toBe('_blank');
    expect(link.attributes('rel')).toBe('noopener');
  });
});
