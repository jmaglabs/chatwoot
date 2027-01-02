import { flushPromises, mount } from '@vue/test-utils';
import { createMemoryHistory, createRouter } from 'vue-router';
import { withFullI18n } from 'test-i18n';
import SocialOverviewAPI from 'dashboard/api/socialOverview';
import { routes as commentRoutes } from '../../../instagramComments/instagramComments.routes';
import { routes as googleRoutes } from '../../../googleBusiness/googleBusiness.routes';
import { routes as socialRoutes } from '../../social.routes';
import SocialOverview from '../SocialOverview.vue';

withFullI18n();

vi.mock('dashboard/api/socialOverview', () => ({ default: { get: vi.fn() } }));
vi.mock('shared/components/charts/BarChart.vue', () => ({
  default: {
    name: 'BarChart',
    props: [
      'data',
      'ariaLabel',
      'height',
      'stacked',
      'maxBarWidth',
      'barGap',
      'yTickCount',
      'yStepSize',
      'formatValue',
      'timeseries',
    ],
    template: '<div data-chart />',
  },
}));
vi.mock('@chatwoot/viz', () => ({
  HeatmapChart: {
    name: 'HeatmapChart',
    props: [
      'data',
      'ariaLabel',
      'colors',
      'zeroColor',
      'formatValue',
      'rowLabelWidth',
      'cellMinWidth',
      'cellHeight',
      'gap',
    ],
    template: '<div data-heatmap />',
  },
}));
// The real one logs in at the network.
vi.mock('../../components/ReconnectButton.vue', () => ({
  default: {
    name: 'ReconnectButton',
    props: ['connection'],
    emits: ['reconnected'],
    template:
      '<button type="button" data-reconnect @click="$emit(\'reconnected\')" />',
  },
}));

// Everything below is made up: no profile, post, review or person is real.
const ACCOUNT = 7;
const OTHER_ACCOUNT = 8;
const HOME = `/app/accounts/${ACCOUNT}/hub/social`;
const inAccount = path => `/app/accounts/${ACCOUNT}/${path}`;

// The permissions the session carries for each kind of person.
const ADMINISTRATOR = ['administrator'];
const AGENT = ['agent'];
// A custom role that only manages the networks: no comments, no reviews.
const PUBLISHER = ['custom_role', 'social_manage'];

// An account with the modules of Instagram and of Facebook turned off: what
// it has of the social networks is only Google Business.
const WITHOUT_META = { channel_instagram: false, channel_facebook: false };

// The access rules are the real ones (usePolicy over the routes of the
// system): only the session and the account are made up.
const storeFor = (permissions, modules = {}) => ({
  getters: {
    getCurrentUser: {
      id: 3,
      accounts: [ACCOUNT, OTHER_ACCOUNT].map(id => ({
        id,
        permissions,
        systems: ['chat', 'social'],
      })),
    },
    'accounts/getAccount': id => ({
      id,
      features: {
        channel_instagram: true,
        channel_facebook: true,
        crm_ads: true,
        ...modules,
      },
    }),
    'accounts/isFeatureEnabledonAccount': () => true,
    'globalConfig/isOnChatwootCloud': false,
    'globalConfig/isACustomBrandedInstance': false,
    'globalConfig/isMetaInboxCreationDisabled': false,
    'globalConfig/isMetaMessageSendingDisabled': false,
  },
  dispatch: vi.fn(),
});

const page = { template: '<div />' };
const ONLY_ADMINISTRATORS = { permissions: ['administrator'] };
// The pages of the system come from its own route files. The ones outside
// it are written here with the access they have in the panel.
const routerAt = async address => {
  const router = createRouter({
    history: createMemoryHistory(),
    routes: [
      {
        path: '/app/accounts/:accountId',
        component: page,
        children: [
          { path: 'hub/:hub', name: 'nav_hub', component: page },
          ...commentRoutes,
          ...googleRoutes,
          ...socialRoutes,
          {
            path: 'crm/ads',
            name: 'crm_ads',
            meta: { ...ONLY_ADMINISTRATORS, featureFlag: 'crm_ads' },
            component: page,
          },
          {
            path: 'settings/inboxes/new/:sub_page',
            name: 'settings_inboxes_page_channel',
            meta: { ...ONLY_ADMINISTRATORS, featureFlag: 'inbox_management' },
            component: page,
          },
          {
            path: 'settings/google-business',
            name: 'google_business_settings',
            meta: { ...ONLY_ADMINISTRATORS, featureFlag: 'inbox_management' },
            component: page,
          },
          {
            path: 'settings/meta',
            name: 'meta_capi_settings',
            meta: ONLY_ADMINISTRATORS,
            component: page,
          },
          {
            path: 'settings/google-ads',
            name: 'google_ads_settings',
            meta: { ...ONLY_ADMINISTRATORS, featureFlag: 'crm_ads' },
            component: page,
          },
        ],
      },
    ],
  });
  await router.push(address);
  await router.isReady();
  return router;
};

const pair = (value, previous) => ({ value, previous });
const daysFrom = (first, count, build) =>
  Array.from({ length: count }, (_, index) => {
    const day = new Date(`${first}T12:00:00Z`);
    day.setUTCDate(day.getUTCDate() + index);
    return { date: day.toISOString().slice(0, 10), ...build(index) };
  });
// Seconds since 1970 of a moment in the middle of a day, so that the day is
// the same in the time of any computer.
const at = (month, day, hour = 15, minute = 0) =>
  Date.UTC(2027, month - 1, day, hour, minute) / 1000;

const PERIOD = {
  days: 30,
  from: '2027-03-02',
  to: '2027-03-31',
  previous_from: '2027-01-31',
  previous_to: '2027-03-01',
  time_zone: 'America/Sao_Paulo',
};
const QUARTER = {
  ...PERIOD,
  days: 90,
  from: '2027-01-01',
  previous_from: '2026-10-03',
  previous_to: '2026-12-31',
};

const PAGE_INBOX = {
  kind: 'inbox',
  id: 4,
  name: 'Shop',
  label: 'Shop (Page)',
  network: 'facebook',
  state: 'reconnect',
};
const INSTAGRAM_INBOX = {
  kind: 'inbox',
  id: 9,
  name: 'Shop',
  label: 'Shop (@shop)',
  network: 'instagram',
  state: 'ok',
};
const GOOGLE_PROFILE = {
  kind: 'google',
  id: 2,
  name: 'Shop Downtown',
  label: 'Shop Downtown',
  network: 'google',
  state: 'ok',
};
const AD_ACCOUNT = {
  kind: 'ads',
  id: 12,
  name: 'Shop ads',
  label: 'Shop ads',
  network: 'meta_ads',
  state: 'ok',
};
const CONNECTIONS = [PAGE_INBOX, INSTAGRAM_INBOX, GOOGLE_PROFILE, AD_ACCOUNT];

// 40 comments in the month, 30 of them answered; the 6th of March is the
// busiest day (11 comments, 6 answered).
const commentsOf = (over = {}) => ({
  awaiting: 7,
  for_team: 2,
  to_approve: 3,
  inboxes: [
    { id: 4, awaiting: 2, for_team: 2, to_approve: 0 },
    { id: 9, awaiting: 5, for_team: 0, to_approve: 3 },
  ],
  received: pair(40, 32),
  answered: pair(30, 16),
  response_seconds: pair(5400, 7200),
  answered_by: { team: 24, automation: 4, ai: 2 },
  by_network: { instagram: 28, facebook: 12 },
  daily: daysFrom('2027-03-02', 30, index => {
    if (index === 4) return { received: 11, answered: 6 };
    return { received: 1, answered: index < 25 ? 1 : 0 };
  }),
  // Monday from 9h to 12h gets the most: 18 of the 26.
  hours: [
    [1, 9, 12],
    [1, 10, 6],
    [3, 14, 5],
    [5, 20, 3],
  ],
  ...over,
});

const postsOf = (over = {}) => ({
  published: pair(12, 9),
  likes: pair(340, 280),
  comments: pair(58, 41),
  likes_known: 10,
  daily: daysFrom('2027-03-02', 30, index => ({
    instagram: index < 8 ? 1 : 0,
    facebook: index > 9 && index < 14 ? 1 : 0,
  })),
  top: [
    {
      id: 71,
      inbox_id: 9,
      caption: 'New collection in the shop',
      media_type: 'IMAGE',
      product_type: 'FEED',
      permalink: 'https://social.example/p/abc',
      thumbnail_url: 'https://cdn.example/71.jpg',
      posted_at: at(3, 10),
      comments_count: 14,
      like_count: 120,
      network: 'instagram',
    },
    {
      id: 72,
      inbox_id: 4,
      caption: '',
      media_type: 'IMAGE',
      product_type: null,
      // Not a web address: it must never become a link.
      permalink: 'javascript:alert(1)', // eslint-disable-line no-script-url
      thumbnail_url: null,
      posted_at: at(3, 12),
      comments_count: 3,
      like_count: null,
      network: 'facebook',
    },
  ],
  ...over,
});

const publicationsOf = (over = {}) => ({
  any: true,
  waiting: {
    posts: { scheduled: 2, drafts: 1, failed: 1 },
    stories: { scheduled: 1, drafts: 0, failed: 2 },
  },
  next: [
    {
      id: 31,
      kind: 'post',
      caption: 'Launch day',
      status: 'scheduled',
      scheduled_at: at(4, 2, 13, 30),
      published_at: null,
      networks: ['instagram', 'facebook'],
    },
    {
      id: 32,
      kind: 'story',
      caption: '',
      status: 'publishing',
      scheduled_at: at(4, 1),
      published_at: null,
      networks: ['instagram'],
    },
    {
      id: 33,
      kind: 'post',
      caption: null,
      status: 'scheduled',
      scheduled_at: at(4, 3),
      published_at: null,
      networks: ['facebook'],
    },
  ],
  made: { posts: pair(6, 4), stories: pair(3, 0) },
  story_rules: { total: 2, active: 1 },
  files: 18,
  ...over,
});
// An account that never made a post, a story or a file here.
const UNUSED_PUBLICATIONS = publicationsOf({
  any: false,
  waiting: {
    posts: { scheduled: 0, drafts: 0, failed: 0 },
    stories: { scheduled: 0, drafts: 0, failed: 0 },
  },
  next: [],
  made: { posts: pair(0, 0), stories: pair(0, 0) },
  story_rules: { total: 0, active: 0 },
  files: 0,
});

const automationsOf = (over = {}) => ({
  total: 3,
  active: 2,
  runs: pair(20, 10),
  directs: pair(12, 6),
  public_replies: pair(8, 4),
  conversations: pair(5, 2),
  failed: pair(1, 3),
  top: [
    { id: 5, name: 'Price by direct', runs: 14 },
    { id: 6, name: 'Thanks', runs: 6 },
  ],
  ...over,
});

const reviewsOf = (over = {}) => ({
  awaiting: 4,
  negative_awaiting: 1,
  suggested: 2,
  rating: 4.6,
  total: 230,
  new: pair(12, 8),
  replied: pair(9, 8),
  average: pair(4.5, 4.1),
  response_seconds: pair(86400, 43200),
  by_rating: { 1: 1, 2: 0, 3: 1, 4: 3, 5: 7 },
  latest: [
    {
      id: 91,
      rating: 5,
      reviewer_name: 'Riley Sample',
      profile_id: 2,
      profile: 'Shop Downtown',
      comment: 'Great service',
      reviewed_at: at(3, 20),
      replied: true,
    },
    {
      id: 92,
      rating: 2,
      reviewer_name: null,
      profile_id: 2,
      profile: 'Shop Downtown',
      comment: null,
      reviewed_at: at(3, 18),
      replied: false,
    },
  ],
  ...over,
});

const adsOf = (over = {}) => ({
  conversations: pair(30, 24),
  connected: true,
  currency: 'BRL',
  currencies: ['BRL', 'USD'],
  spend: pair(1500.5, 1200),
  impressions: pair(42000, 39000),
  clicks: pair(900, 700),
  linked_conversations: pair(25, 20),
  cost_per_conversation: pair(60.02, 60),
  daily: daysFrom('2027-03-02', 30, index => ({
    conversations: index === 2 ? 4 : 1,
    spend: index === 3 ? 200.5 : 44.83,
  })),
  ...over,
});

// What an administrator gets in an account that uses everything.
const everything = (over = {}) => ({
  period: PERIOD,
  comments: commentsOf(),
  posts: postsOf(),
  publications: publicationsOf(),
  automations: automationsOf(),
  reviews: reviewsOf(),
  ads: adsOf(),
  connections: CONNECTIONS,
  missing: [],
  ...over,
});
// What the API sends to who has nothing to see.
const nothing = (over = {}) => ({
  period: PERIOD,
  comments: null,
  posts: null,
  publications: null,
  automations: null,
  reviews: null,
  ads: null,
  connections: [],
  missing: [],
  ...over,
});

const answerWith = payload =>
  SocialOverviewAPI.get.mockResolvedValue({ data: payload });

// Keeps every request open until the spec answers it. As with the real
// client, a request dropped for a newer one fails as cancelled.
const holdAnswers = () => {
  const requests = [];
  SocialOverviewAPI.get.mockImplementation(
    ({ days, signal }) =>
      new Promise((resolve, reject) => {
        signal.addEventListener('abort', () =>
          reject(
            Object.assign(new Error('canceled'), { name: 'CanceledError' })
          )
        );
        requests.push({
          days,
          answer: data => resolve({ data }),
          fail: () => reject(new Error('Request failed')),
        });
      })
  );
  return requests;
};

describe('SocialOverview', () => {
  let wrapper;
  let router;

  const open = async ({
    address = HOME,
    person = ADMINISTRATOR,
    modules = {},
  } = {}) => {
    router = await routerAt(address);
    wrapper = mount(SocialOverview, {
      attachTo: document.body,
      slots: { default: '<nav data-shortcuts />' },
      global: {
        plugins: [router],
        config: { globalProperties: { $store: storeFor(person, modules) } },
      },
    });
    await flushPromises();
    return wrapper;
  };

  const blocks = () =>
    wrapper
      .findAll('[data-overview-block]')
      .map(block => block.attributes('data-overview-block'));
  const blockOf = name => wrapper.find(`[data-overview-block="${name}"]`);
  const linkOf = name =>
    blockOf(name).find('[data-overview-link]').attributes('href');
  const statsOf = name =>
    blockOf(name)
      .findAll('[data-stat]')
      .map(stat => stat.attributes('data-stat'));
  // A tile: its number, how it moved (in words and as a color) and all it says.
  const statOf = (name, key) => {
    const stat = blockOf(name).find(`[data-stat="${key}"]`);
    const move = stat.find('[data-stat-move]');
    return {
      value: stat.find('dd').text(),
      move: move.exists() ? move.attributes('title') : null,
      tone: move.exists()
        ? move.classes().find(item => item.startsWith('text-n-'))
        : null,
      text: stat.text(),
    };
  };
  const chartOf = name => wrapper.find(`[data-overview-chart="${name}"]`);
  const barsOf = title =>
    wrapper
      .findAllComponents({ name: 'BarChart' })
      .find(chart => chart.props('ariaLabel') === title);
  // The rows of a list of bars: [key, label, number].
  const barListOf = selector =>
    wrapper.findAll(`${selector} [data-bar]`).map(bar => [
      bar.attributes('data-bar'),
      ...bar
        .find('span')
        .findAll('a, span')
        .map(part => part.text()),
    ]);
  const periodButtons = () => wrapper.findAll('[data-overview-periods] button');
  const activePeriod = () =>
    periodButtons()
      .find(button => button.classes().includes('text-n-blue-11'))
      ?.text();

  beforeEach(() => {
    SocialOverviewAPI.get.mockReset();
  });

  afterEach(() => {
    wrapper?.unmount();
  });

  describe('while the numbers load', () => {
    it('shows the shape of the page and the areas, and asks for 30 days', async () => {
      holdAnswers();
      await open();

      expect(
        wrapper.find('[data-overview-skeleton]').attributes('aria-label')
      ).toBe('Loading the overview');
      expect(wrapper.find('[data-shortcuts]').exists()).toBe(true);
      expect(wrapper.find('[data-overview-now]').exists()).toBe(false);
      expect(SocialOverviewAPI.get).toHaveBeenCalledTimes(1);
      expect(SocialOverviewAPI.get).toHaveBeenCalledWith({
        days: 30,
        signal: expect.any(AbortSignal),
      });
    });

    it('puts the areas between what waits and the numbers of the period', async () => {
      answerWith(everything());
      await open();

      const PARTS = [
        'data-overview-now',
        'data-shortcuts',
        'data-overview-period',
        'data-connections',
      ];
      const order = wrapper
        .findAll(PARTS.map(part => `[${part}]`).join(', '))
        .map(part => PARTS.find(name => name in part.attributes()));
      expect(order).toEqual(PARTS);
      expect(wrapper.find('[data-overview-skeleton]').exists()).toBe(false);
    });
  });

  describe('what needs the person now', () => {
    // [what, how many, as it reads, the list it opens]
    const WAITING = [
      ['FAILED_POSTS', '1', 'failed post', 'social/posts?view=failed'],
      ['FAILED_STORIES', '2', 'failed stories', 'social/stories?view=failed'],
      ['RECONNECT', '1', 'connection to reconnect', null],
      [
        'COMMENTS_AWAITING',
        '7',
        'unanswered comments',
        'instagram/comments?inbox=9&post=all&filter=awaiting',
      ],
      [
        'COMMENTS_FOR_TEAM',
        '2',
        'comments the AI left to the team',
        'instagram/comments?inbox=4&post=all&filter=needs_you',
      ],
      [
        'COMMENTS_TO_APPROVE',
        '3',
        'AI replies to comments waiting for approval',
        'instagram/comments?inbox=9&post=all&filter=suggested',
      ],
      [
        'REVIEWS_AWAITING',
        '4',
        'Google reviews without a reply',
        'google-business/reviews?status=awaiting',
      ],
      [
        'REVIEWS_SUGGESTED',
        '2',
        'suggested replies to reviews waiting for approval',
        'google-business/reviews?status=suggested',
      ],
    ];

    beforeEach(async () => {
      answerWith(everything());
      await open();
    });

    it('lists what stops the work first', () => {
      expect(
        wrapper.findAll('[data-now]').map(item => item.attributes('data-now'))
      ).toEqual(WAITING.map(([key]) => key));
    });

    it.each(WAITING)(
      'tells how many wait and opens their list (%s)',
      (key, amount, label, path) => {
        const opener = wrapper.find(`[data-now="${key}"] > :first-child`);

        expect(opener.text()).toMatch(new RegExp(`^${amount}\\s*${label}$`));
        expect(opener.attributes('href')).toBe(
          path ? inAccount(path) : undefined
        );
      }
    );

    it('splits the comments by profile when two or more have some', () => {
      const parts = wrapper.findAll(
        '[data-now="COMMENTS_AWAITING"] [data-now-part]'
      );

      expect(
        parts.map(part => [
          part.attributes('data-now-part'),
          part.text(),
          part.attributes('href'),
        ])
      ).toEqual([
        [
          '9',
          'Shop: 5',
          inAccount('instagram/comments?inbox=9&post=all&filter=awaiting'),
        ],
        [
          '4',
          'Shop: 2',
          inAccount('instagram/comments?inbox=4&post=all&filter=awaiting'),
        ],
      ]);
      // Two profiles of the same name: the network tells them apart.
      expect(parts[0].find('.i-ri-instagram-line').exists()).toBe(true);
      expect(parts[1].find('.i-ri-facebook-circle-fill').exists()).toBe(true);
      expect(
        wrapper.find('[data-now="COMMENTS_FOR_TEAM"] [data-now-part]').exists()
      ).toBe(false);
    });

    it('points at the reviews with few stars, which ask for an answer first', () => {
      const negative = wrapper.find(
        '[data-now="REVIEWS_AWAITING"] [data-now-part="negative"]'
      );

      expect(negative.text()).toBe('Negative (1 to 3): 1');
      expect(negative.attributes('href')).toBe(
        inAccount('google-business/reviews?rating=negative&status=awaiting')
      );
    });

    it('takes the person to the connections, further down the page', async () => {
      const connections = wrapper.find('[data-connections]').element;
      expect(document.activeElement).not.toBe(connections);

      await wrapper.find('[data-now="RECONNECT"] button').trigger('click');

      expect(document.activeElement).toBe(connections);
    });

    it('shows what goes out next, what still waits opening its editor', () => {
      const items = wrapper.findAll('[data-upcoming-item]');

      // The story is already going out: its editor would only refuse it.
      expect(items.map(item => item.attributes('href'))).toEqual([
        inAccount('social/posts/31/edit'),
        undefined,
        inAccount('social/posts/33/edit'),
      ]);
      expect(items[1].element.tagName).toBe('DIV');
      // 13:30 UTC, in the time of the account.
      expect(items[0].text()).toMatch(/Apr 2, 2027, 10:30\sAM/);
      expect(items[0].text()).toContain('Post');
      expect(items[0].text()).toContain('Instagram');
      expect(items[0].text()).toContain('Facebook');
      expect(items[0].text()).toContain('Launch day');
      expect(items[1].text()).toContain('Going out now');
      expect(items[1].text()).toContain('Story');
    });

    it('misses the caption of a post, never the one of a story', () => {
      const items = wrapper.findAll('[data-upcoming-item]');

      expect(items[1].text()).not.toContain('No caption');
      expect(items[2].text()).toContain('No caption');
    });

    it('leaves the lists of the scheduled ones one tap away', () => {
      expect(
        wrapper
          .findAll('[data-upcoming-links] a')
          .map(link => [link.text(), link.attributes('href')])
      ).toEqual([
        [
          'See the scheduled posts (2)',
          inAccount('social/posts?view=scheduled'),
        ],
        [
          'See the scheduled stories (1)',
          inAccount('social/stories?view=scheduled'),
        ],
      ]);
    });
  });

  describe('with nothing waiting', () => {
    it('says so in one line', async () => {
      answerWith(
        everything({
          comments: commentsOf({
            awaiting: 0,
            for_team: 0,
            to_approve: 0,
            inboxes: [],
          }),
          reviews: reviewsOf({
            awaiting: 0,
            negative_awaiting: 0,
            suggested: 0,
          }),
          publications: UNUSED_PUBLICATIONS,
          connections: [INSTAGRAM_INBOX, GOOGLE_PROFILE],
        })
      );
      await open();

      expect(wrapper.find('[data-now-clear]').text()).toBe(
        'Nothing is waiting for you right now.'
      );
      expect(wrapper.find('[data-now]').exists()).toBe(false);
      expect(wrapper.find('[data-upcoming]').exists()).toBe(false);
    });

    it('keeps one profile without the split by profile', async () => {
      answerWith(
        everything({
          comments: commentsOf({
            awaiting: 5,
            inboxes: [{ id: 9, awaiting: 5, for_team: 0, to_approve: 0 }],
          }),
        })
      );
      await open();

      expect(wrapper.find('[data-now="COMMENTS_AWAITING"]').exists()).toBe(
        true
      );
      expect(
        wrapper.find('[data-now="COMMENTS_AWAITING"] [data-now-part]').exists()
      ).toBe(false);
    });
  });

  describe('the numbers of the period', () => {
    beforeEach(async () => {
      answerWith(everything());
      await open();
    });

    it('draws first what has numbers today, under the days they cover', () => {
      expect(blocks()).toEqual([
        'social',
        'google',
        'ads',
        'automations',
        'made',
      ]);
      expect(wrapper.find('[data-overview-range]').text()).toBe(
        'From 03/02/2027 to 03/31/2027, compared with the 30 days before.'
      );
      expect(
        wrapper.find('[data-overview-periods]').attributes('aria-label')
      ).toBe('Period');
      expect(activePeriod()).toBe('30 days');
      // An account that uses everything has no first step left.
      expect(wrapper.find('[data-next-steps]').exists()).toBe(false);
    });

    it('tells the posts and the comments, and how they moved', () => {
      expect(statsOf('social')).toEqual([
        'PUBLISHED',
        'ENGAGEMENT',
        'RECEIVED',
        'ANSWERED',
        'RESPONSE_TIME',
      ]);
      expect(statOf('social', 'PUBLISHED')).toMatchObject({
        value: '12',
        move: '33% more than in the 30 days before',
        tone: 'text-n-teal-11',
      });
      expect(statOf('social', 'PUBLISHED').text).toContain(
        'Instagram: 8 · Facebook: 4'
      );
      expect(statOf('social', 'RECEIVED')).toMatchObject({
        value: '40',
        move: '25% more than in the 30 days before',
        tone: 'text-n-teal-11',
      });
      expect(statOf('social', 'RECEIVED').text).toContain('Before: 32');
      expect(statOf('social', 'RECEIVED').text).toContain(
        'Instagram: 28 · Facebook: 12'
      );
      expect(linkOf('social')).toBe(inAccount('instagram/comments'));
    });

    it('takes no side on what an older post had more days to get', () => {
      const engagement = statOf('social', 'ENGAGEMENT');

      expect(engagement).toMatchObject({
        value: '398',
        move: '24% more than in the 30 days before',
        tone: 'text-n-slate-11',
      });
      expect(engagement.text).toContain(
        '340 likes and 58 comments on the posts of the period.'
      );
      expect(engagement.text).toContain('Likes counted on 10 of 12 posts.');
    });

    it('reads a rate and a time as what they are', () => {
      // A rate moves in points: "50% more" would mislead.
      expect(statOf('social', 'ANSWERED')).toMatchObject({
        value: '75%',
        move: 'More than in the 30 days before',
        tone: 'text-n-teal-11',
      });
      expect(statOf('social', 'ANSWERED').text).toContain('Before: 50%');
      expect(statOf('social', 'ANSWERED').text).toContain('30 of 40');
      // Less time to answer is the good side.
      expect(statOf('social', 'RESPONSE_TIME')).toMatchObject({
        value: '1h 30m',
        move: '25% less than in the 30 days before',
        tone: 'text-n-teal-11',
      });
      expect(statOf('social', 'RESPONSE_TIME').text).toContain('Before: 2h');
    });

    it('draws the comments of each day, answered or not', () => {
      const bars = barsOf('Comments per day');
      const { categories, series } = bars.props('data');

      expect(bars.props('stacked')).toBe(true);
      expect(categories).toHaveLength(30);
      expect(categories[4]).toBe('03/06');
      expect(series.map(({ id, label }) => [id, label])).toEqual([
        ['answered', 'Answered'],
        ['unanswered', 'Without an answer'],
      ]);
      expect([series[0].data[4], series[1].data[4]]).toEqual([6, 5]);
      // Counts never show half a comment on the axis: the step is told only
      // when the chart would pick one under 1.
      const step = bars.props('yStepSize');
      expect(step({ max: 1, min: 0, tickCount: 3 })).toBe(1);
      expect(step({ max: 40, min: 0, tickCount: 3 })).toBeUndefined();
      expect(chartOf('comments').text()).toContain(
        'Most comments: 03/06 (11).'
      );
      expect(
        chartOf('comments')
          .findAll('[data-chart-legend] li')
          .map(item => item.text())
      ).toEqual(['Answered', 'Without an answer']);
    });

    it('gives the same numbers in a table, for who does not see the bars', () => {
      const table = chartOf('comments').find('[data-chart-table]');

      expect(table.find('summary').text()).toBe('See the numbers in a table');
      expect(table.findAll('thead th').map(cell => cell.text())).toEqual([
        'Day',
        'Answered',
        'Without an answer',
        'Total',
      ]);
      expect(
        table
          .findAll('tbody tr')[4]
          .findAll('th, td')
          .map(cell => cell.text())
      ).toEqual(['03/06', '6', '5', '11']);
    });

    it('leaves nothing around the bars that would clip the box over a bar', () => {
      // The box opens past the top of the drawing: a scrolling holder around
      // the chart would cut its first line.
      const card = chartOf('comments').element;
      const around = [];
      let holder = barsOf('Comments per day').element.parentElement;
      while (holder && card.contains(holder)) {
        around.push(...holder.classList);
        holder = holder.parentElement;
      }

      expect(around.length).toBeGreaterThan(0);
      expect(around.filter(name => name.includes('overflow'))).toEqual([]);
    });

    it('draws the posts of each day by network', () => {
      const bars = barsOf('Posts per day');

      expect(
        bars.props('data').series.map(({ id, label }) => [id, label])
      ).toEqual([
        ['instagram', 'Instagram'],
        ['facebook', 'Facebook'],
      ]);
      expect(chartOf('posts').text()).toContain('Most posts: 03/02 (1).');
    });

    it('shows when people comment, in blocks of three hours', () => {
      const heatmap = wrapper.findComponent({ name: 'HeatmapChart' });
      const { columns, rows } = heatmap.props('data');

      expect(heatmap.props('ariaLabel')).toBe('When people comment');
      expect(columns.map(column => column.label)).toEqual([
        '0h',
        '3h',
        '6h',
        '9h',
        '12h',
        '15h',
        '18h',
        '21h',
      ]);
      expect(rows.map(row => row.label)).toEqual([
        'Sun',
        'Mon',
        'Tue',
        'Wed',
        'Thu',
        'Fri',
        'Sat',
      ]);
      expect(rows[1].data[3]).toBe(18);
      expect(heatmap.props('formatValue')(1)).toBe('1 comment');
      expect(heatmap.props('formatValue')(18)).toBe('18 comments');
      expect(blockOf('social').text()).toContain(
        'Busiest time: Monday, from 9h to 12h.'
      );
      expect(wrapper.find('[data-heatmap-scale]').text()).toMatch(
        /^Less\s*More$/
      );
    });

    it('tells who answered when it was not only the team', () => {
      expect(barListOf('[data-overview-answered-by]')).toEqual([
        ['team', 'Team', '24'],
        ['automation', 'Automations', '4'],
        ['ai', 'AI', '2'],
      ]);
    });

    it('highlights the posts that drew the most, with the way to them', () => {
      const [first, second] = wrapper.findAll('[data-top-post]');
      const link = first.find('[data-top-post-link]');

      expect(first.find('img').attributes('src')).toBe(
        'https://cdn.example/71.jpg'
      );
      expect(first.text()).toContain('New collection in the shop');
      expect(first.text()).toContain('03/10/2027');
      expect(first.text()).toContain('120 likes');
      expect(first.text()).toContain('14 comments');
      expect(first.find('[data-top-post-comments]').attributes('href')).toBe(
        inAccount('instagram/comments?inbox=9&post=71')
      );
      expect(link.text()).toBe('View on Instagram');
      expect(link.attributes()).toMatchObject({
        href: 'https://social.example/p/abc',
        target: '_blank',
        rel: 'noopener noreferrer',
      });

      // No caption, no picture, no likes told and an address that is not a
      // web one: each has its own way out.
      expect(second.text()).toContain('Post without a caption');
      expect(second.text()).toContain('3 comments');
      expect(second.text()).not.toMatch(/likes?/);
      expect(second.find('[role="img"]').attributes('aria-label')).toBe(
        'Picture unavailable'
      );
      expect(second.find('[data-top-post-link]').exists()).toBe(false);
      expect(second.find('[data-top-post-comments]').attributes('href')).toBe(
        inAccount('instagram/comments?inbox=4&post=72')
      );
    });

    it('tells the reviews of Google and how they were answered', () => {
      expect(statsOf('google')).toEqual([
        'RATING',
        'NEW',
        'AVERAGE',
        'REPLIED',
        'RESPONSE_TIME',
      ]);
      expect(statOf('google', 'RATING').value).toBe('4.6');
      expect(statOf('google', 'RATING').text).toContain('From 230 reviews');
      // More reviews can be good or bad news.
      expect(statOf('google', 'NEW')).toMatchObject({
        value: '12',
        move: '50% more than in the 30 days before',
        tone: 'text-n-slate-11',
      });
      expect(statOf('google', 'AVERAGE')).toMatchObject({
        value: '4.5',
        move: 'More than in the 30 days before',
        tone: 'text-n-teal-11',
      });
      expect(statOf('google', 'AVERAGE').text).toContain('Before: 4.1');
      expect(statOf('google', 'REPLIED')).toMatchObject({
        value: '75%',
        move: 'Less than in the 30 days before',
        tone: 'text-n-ruby-11',
      });
      expect(statOf('google', 'REPLIED').text).toContain('9 of 12');
      // More time to reply is the bad side.
      expect(statOf('google', 'RESPONSE_TIME')).toMatchObject({
        value: '1d',
        move: '100% more than in the 30 days before',
        tone: 'text-n-ruby-11',
      });
      expect(linkOf('google')).toBe(inAccount('google-business/reviews'));
    });

    it('splits the new reviews by rating, from five stars to one', () => {
      expect(barListOf('[data-overview-by-rating]')).toEqual([
        ['5', '5 stars', '7'],
        ['4', '4 stars', '3'],
        ['3', '3 stars', '1'],
        ['2', '2 stars', '0'],
        ['1', '1 star', '1'],
      ]);
    });

    it('shows the latest reviews, with the way to answer the ones that wait', () => {
      const [answered, waiting] = wrapper.findAll('[data-latest-review]');

      expect(answered.find('[role="img"]').attributes('aria-label')).toBe(
        '5 of 5 stars'
      );
      expect(answered.text()).toContain('Riley Sample');
      expect(answered.text()).toContain('03/20/2027');
      expect(answered.text()).toContain('Great service');
      expect(answered.text()).toContain('Replied');
      expect(answered.find('[data-latest-review-reply]').exists()).toBe(false);
      // One profile connected: no need to tell which one it is about.
      expect(answered.text()).not.toContain('Shop Downtown');

      expect(waiting.text()).toContain('Anonymous customer');
      expect(waiting.text()).toContain('Rating without a comment');
      expect(waiting.text()).toContain('No reply');
      expect(
        waiting.find('[data-latest-review-reply]').attributes('href')
      ).toBe(inAccount('google-business/reviews?profile=2&status=awaiting'));
    });

    it('tells what the ads spent and brought', () => {
      expect(statsOf('ads')).toEqual([
        'CONVERSATIONS',
        'SPEND',
        'IMPRESSIONS',
        'CLICKS',
        'COST',
      ]);
      expect(statOf('ads', 'CONVERSATIONS')).toMatchObject({
        value: '30',
        move: '25% more than in the 30 days before',
        tone: 'text-n-teal-11',
      });
      // Spending more or less is a choice.
      expect(statOf('ads', 'SPEND')).toMatchObject({
        value: 'R$1,500.50',
        tone: 'text-n-slate-11',
      });
      expect(statOf('ads', 'IMPRESSIONS').value).toBe('42,000');
      expect(statOf('ads', 'COST').value).toBe('R$60.02');
      expect(statOf('ads', 'COST').text).toContain(
        'Spend divided by the 25 conversations that came from these ad accounts.'
      );
      expect(wrapper.find('[data-overview-currencies]').text()).toBe(
        'Values in BRL. The ad accounts in other currencies (USD) are in the ads report.'
      );
      expect(linkOf('ads')).toBe(inAccount('crm/ads'));
    });

    it('draws the spend and the conversations of each day, each on its own chart', () => {
      const spend = barsOf('Spend per day');
      const conversations = barsOf('Conversations from ads per day');

      expect(spend.props('data').series.map(serie => serie.id)).toEqual([
        'spend',
      ]);
      // Short on the axis, whole over a bar.
      expect(spend.props('formatValue')(1500)).toBe('1.5K');
      expect(spend.props('formatValue')(200.5, {})).toBe('R$200.50');
      expect(spend.props('yStepSize')).toBeUndefined();
      expect(chartOf('spend').text()).toContain(
        'Highest spend: 03/05 (R$200.50).'
      );
      // One series needs no legend.
      expect(chartOf('spend').find('[data-chart-legend]').exists()).toBe(false);
      expect(
        chartOf('spend')
          .findAll('[data-chart-table] thead th')
          .map(cell => cell.text())
      ).toEqual(['Day', 'Spend']);

      expect(conversations.props('data').series.map(serie => serie.id)).toEqual(
        ['conversations']
      );
      expect(chartOf('ad-conversations').text()).toContain(
        'Most conversations: 03/04 (4).'
      );
    });

    it('tells what the automations did and which ones ran the most', () => {
      expect(blockOf('automations').text()).toContain('2 of 3 turned on');
      expect(statsOf('automations')).toEqual([
        'RUNS',
        'DIRECTS',
        'PUBLIC_REPLIES',
        'CONVERSATIONS',
        'FAILED',
      ]);
      expect(statOf('automations', 'RUNS')).toMatchObject({
        value: '20',
        tone: 'text-n-slate-11',
      });
      // Fewer failures is the good side.
      expect(statOf('automations', 'FAILED')).toMatchObject({
        value: '1',
        move: '67% less than in the 30 days before',
        tone: 'text-n-teal-11',
      });
      expect(
        wrapper
          .findAll('[data-overview-top-automations] [data-bar]')
          .map(bar => [bar.text(), bar.find('a').attributes('href')])
      ).toEqual([
        [
          expect.stringMatching(/^Price by direct\s*14$/),
          inAccount('instagram/automations/5/history'),
        ],
        [
          expect.stringMatching(/^Thanks\s*6$/),
          inAccount('instagram/automations/6/history'),
        ],
      ]);
      expect(linkOf('automations')).toBe(inAccount('instagram/automations'));
    });

    it('tells what went out from here and what is kept', () => {
      expect(statsOf('made')).toEqual([
        'POSTS',
        'STORIES',
        'STORY_RULES',
        'DRAFTS',
        'FILES',
      ]);
      expect(statOf('made', 'POSTS')).toMatchObject({
        value: '6',
        move: '50% more than in the 30 days before',
      });
      // From none to three: there is no "how far".
      expect(statOf('made', 'STORIES')).toMatchObject({
        value: '3',
        move: 'More than in the 30 days before',
      });
      expect(statOf('made', 'STORY_RULES').value).toBe('1 of 2');
      expect(statOf('made', 'DRAFTS').value).toBe('1');
      expect(statOf('made', 'FILES').value).toBe('18');
      expect(linkOf('made')).toBe(inAccount('social/posts'));
    });
  });

  describe('only what exists', () => {
    it('turns what was never tried into next steps, not into zeros', async () => {
      answerWith(
        everything({
          publications: UNUSED_PUBLICATIONS,
          automations: { total: 0, active: 0 },
        })
      );
      await open();

      expect(blocks()).toEqual(['social', 'google', 'ads']);
      expect(wrapper.find('[data-upcoming]').exists()).toBe(false);
      expect(
        wrapper
          .findAll('[data-next-step]')
          .map(step => [
            step.attributes('data-next-step'),
            step.find('a').text(),
            step.find('a').attributes('href'),
          ])
      ).toEqual([
        ['FIRST_POST', 'Create a post', inAccount('social/posts/new')],
        [
          'STORY_RULE',
          'Create an automatic story',
          inAccount('social/stories/automatic/new'),
        ],
        [
          'AUTOMATION',
          'Create an automation',
          inAccount('instagram/automations/new'),
        ],
        ['LIBRARY', 'Open the library', inAccount('social/library')],
      ]);
    });

    it('says a part is quiet in one line', async () => {
      answerWith(
        everything({
          comments: commentsOf({
            received: pair(0, 0),
            answered: pair(0, 0),
            response_seconds: pair(null, null),
            daily: [],
            hours: [],
          }),
          posts: postsOf({
            published: pair(0, 0),
            likes: pair(0, 0),
            comments: pair(0, 0),
            likes_known: 0,
            daily: [],
            top: [],
          }),
          reviews: reviewsOf({
            rating: null,
            total: 0,
            new: pair(0, 0),
            replied: pair(0, 0),
            average: pair(null, null),
            response_seconds: pair(null, null),
            by_rating: {},
            latest: [],
          }),
          automations: automationsOf({ runs: pair(0, 0), top: [] }),
          publications: publicationsOf({
            made: { posts: pair(0, 0), stories: pair(0, 0) },
          }),
        })
      );
      await open();

      expect(blockOf('social').find('[data-overview-empty]').text()).toBe(
        'No posts and no comments in this period.'
      );
      expect(blockOf('social').find('[data-stat]').exists()).toBe(false);
      expect(blockOf('google').find('[data-overview-empty]').text()).toBe(
        'No Google review yet.'
      );
      expect(blockOf('automations').find('[data-overview-empty]').text()).toBe(
        'No automation ran in this period.'
      );
      expect(blockOf('made').find('[data-overview-empty]').text()).toBe(
        'Nothing went out from here in this period.'
      );
      // What is kept still shows: the automatic stories, the drafts, the files.
      expect(statsOf('made')).toEqual(['STORY_RULES', 'DRAFTS', 'FILES']);
    });

    it('shows a dash for a number that does not exist yet', async () => {
      answerWith(
        everything({
          comments: commentsOf({
            answered: pair(0, 0),
            response_seconds: pair(null, 7200),
          }),
          reviews: reviewsOf({ new: pair(0, 3), by_rating: {} }),
        })
      );
      await open();

      expect(statOf('social', 'RESPONSE_TIME')).toMatchObject({
        value: '—',
        move: null,
      });
      expect(wrapper.find('[data-overview-by-rating]').text()).toContain(
        'No new reviews in this period.'
      );
      expect(
        wrapper.find('[data-overview-by-rating] [data-bar]').exists()
      ).toBe(false);
    });

    it('leaves the hours out with too few comments to say anything', async () => {
      answerWith(
        everything({
          comments: commentsOf({
            hours: [
              [1, 9, 12],
              [3, 14, 5],
            ],
          }),
        })
      );
      await open();

      expect(wrapper.findComponent({ name: 'HeatmapChart' }).exists()).toBe(
        false
      );
    });

    it('leaves out who answered when it was only the team', async () => {
      answerWith(
        everything({
          comments: commentsOf({
            answered_by: { team: 30, automation: 0, ai: 0 },
          }),
        })
      );
      await open();

      expect(wrapper.find('[data-overview-answered-by]').exists()).toBe(false);
    });

    it('shows only the conversations from ads without an ad account', async () => {
      answerWith(
        everything({
          ads: {
            conversations: pair(30, 24),
            connected: false,
            daily: daysFrom('2027-03-02', 30, () => ({
              conversations: 1,
              spend: 0,
            })),
          },
          connections: [PAGE_INBOX, INSTAGRAM_INBOX, GOOGLE_PROFILE],
        })
      );
      await open();

      expect(statsOf('ads')).toEqual(['CONVERSATIONS']);
      expect(blockOf('ads').text()).toContain(
        'No ad account is connected, so only the conversations that came from ads appear here.'
      );
      expect(chartOf('spend').exists()).toBe(false);
      expect(chartOf('ad-conversations').exists()).toBe(true);
      expect(wrapper.find('[data-overview-currencies]').exists()).toBe(false);
    });

    it('draws no stars for a review that came without them', async () => {
      answerWith(
        everything({
          reviews: reviewsOf({
            latest: [{ ...reviewsOf().latest[1], rating: null }],
          }),
        })
      );
      await open();

      const review = wrapper.find('[data-latest-review]');
      expect(review.find('[role="img"]').exists()).toBe(false);
      expect(review.text()).toContain('Anonymous customer');
      expect(review.text()).toContain('No reply');
    });

    it('tells the profile of a review when there is more than one', async () => {
      answerWith(
        everything({
          connections: [
            ...CONNECTIONS,
            { ...GOOGLE_PROFILE, id: 3, name: 'Shop Uptown' },
          ],
        })
      );
      await open();

      expect(wrapper.find('[data-latest-review]').text()).toContain(
        'Shop Downtown'
      );
    });
  });

  describe('the day of a post and of a review', () => {
    it('is the one of the account, wherever the page is opened', async () => {
      // 01:30 UTC of April 1st is still the night of March 31st in the
      // account, three hours behind.
      const late = at(4, 1, 1, 30);
      answerWith(
        everything({
          posts: postsOf({ top: [{ ...postsOf().top[0], posted_at: late }] }),
          reviews: reviewsOf({
            latest: [{ ...reviewsOf().latest[0], reviewed_at: late }],
          }),
        })
      );
      await open();

      expect(wrapper.find('[data-top-post]').text()).toContain('03/31/2027');
      expect(wrapper.find('[data-latest-review]').text()).toContain(
        '03/31/2027'
      );
    });
  });

  describe('a longer period', () => {
    it('draws weeks in place of days', async () => {
      answerWith(
        everything({
          period: QUARTER,
          comments: commentsOf({
            daily: daysFrom('2027-01-01', 90, () => ({
              received: 2,
              answered: 1,
            })),
          }),
        })
      );
      await open({ address: `${HOME}?days=90` });

      const bars = barsOf('Comments per week');
      const { categories, series } = bars.props('data');

      // Seven days each, counted back from the last day: the first has six.
      expect(categories).toHaveLength(13);
      expect(series[0].data[0]).toEqual({
        value: 6,
        description: '01/01 – 01/06',
      });
      expect(series[1].data[12]).toBe(7);
      expect(
        chartOf('comments').find('[data-chart-table] thead th').text()
      ).toBe('Week');
      expect(wrapper.find('[data-overview-range]').text()).toBe(
        'From 01/01/2027 to 03/31/2027, compared with the 90 days before.'
      );
    });
  });

  describe('by what the person may open', () => {
    it('gives an agent of one inbox its comments, and nothing to manage', async () => {
      answerWith(
        nothing({
          comments: commentsOf({
            awaiting: 2,
            for_team: 2,
            to_approve: 0,
            inboxes: [{ id: 4, awaiting: 2, for_team: 2, to_approve: 0 }],
          }),
          posts: postsOf(),
          connections: [PAGE_INBOX],
          // Never sent to an agent; even so, no offer would have a way.
          missing: ['google', 'ads'],
        })
      );
      await open({ person: AGENT });

      expect(blocks()).toEqual(['social']);
      expect(linkOf('social')).toBe(inAccount('instagram/comments'));
      expect(
        wrapper.find('[data-now="COMMENTS_AWAITING"] a').attributes('href')
      ).toBe(inAccount('instagram/comments?inbox=4&post=all&filter=awaiting'));
      expect(wrapper.find('[data-top-post-comments]').exists()).toBe(true);
      expect(wrapper.find('[data-next-steps]').exists()).toBe(false);

      const broken = wrapper.find('[data-connection="inbox-4"]');
      expect(broken.text()).toContain('Needs to reconnect');
      expect(broken.text()).toContain('Ask an administrator to reconnect it.');
      expect(broken.find('[data-reconnect]').exists()).toBe(false);
      expect(wrapper.find('[data-connection-offers]').exists()).toBe(false);
    });

    it('gives who only manages the networks no way into the comments', async () => {
      answerWith(
        nothing({
          posts: postsOf(),
          publications: publicationsOf(),
          connections: [PAGE_INBOX, INSTAGRAM_INBOX],
        })
      );
      await open({ person: PUBLISHER });

      expect(blocks()).toEqual(['social', 'made']);
      expect(statsOf('social')).toEqual(['PUBLISHED', 'ENGAGEMENT']);
      expect(blockOf('social').find('[data-overview-link]').exists()).toBe(
        false
      );
      expect(wrapper.find('[data-top-post-comments]').exists()).toBe(false);
      // The post on the network is open to anyone.
      expect(wrapper.find('[data-top-post-link]').exists()).toBe(true);
      // What is theirs opens: the failed posts, the editors, the posts.
      expect(
        wrapper.find('[data-now="FAILED_POSTS"] a').attributes('href')
      ).toBe(inAccount('social/posts?view=failed'));
      expect(wrapper.find('[data-upcoming-item]').attributes('href')).toBe(
        inAccount('social/posts/31/edit')
      );
      expect(linkOf('made')).toBe(inAccount('social/posts'));
      expect(wrapper.find('[data-reconnect]').exists()).toBe(false);
    });

    it('shows an amount without a link to who could not open its page', async () => {
      // Should the server ever send more than the person may open, the page
      // still gives no way in.
      answerWith(everything());
      await open({ person: PUBLISHER });

      const comments = wrapper.find(
        '[data-now="COMMENTS_AWAITING"] > :first-child'
      );
      expect(comments.element.tagName).toBe('DIV');
      expect(comments.text()).toMatch(/^7\s*unanswered comments$/);
      expect(wrapper.find('[data-now="COMMENTS_AWAITING"] a').exists()).toBe(
        false
      );
      expect(wrapper.find('[data-now="REVIEWS_AWAITING"] a').exists()).toBe(
        false
      );
      expect(blockOf('ads').find('[data-overview-link]').exists()).toBe(false);
      expect(blockOf('automations').find('a').exists()).toBe(false);
      expect(wrapper.find('[data-latest-review-reply]').exists()).toBe(false);
    });
  });

  describe('the posts that go only to Google', () => {
    const GOOGLE_POST = {
      id: 34,
      kind: 'post',
      caption: 'Open on Sunday',
      status: 'scheduled',
      scheduled_at: at(4, 2, 13, 30),
      published_at: null,
      networks: ['google'],
    };
    const NO_STORIES = { scheduled: 0, drafts: 0, failed: 0 };
    const steps = () =>
      wrapper
        .findAll('[data-next-step]')
        .map(step => [
          step.attributes('data-next-step'),
          step.find('a').attributes('href'),
        ]);

    it('open in the editor of Google, which has what only Google asks', async () => {
      answerWith(
        everything({ publications: publicationsOf({ next: [GOOGLE_POST] }) })
      );
      await open();

      expect(wrapper.find('[data-upcoming-item]').attributes('href')).toBe(
        inAccount('google-business/posts/34/edit')
      );
      // The lists of every network stay in the posts of the system.
      expect(
        wrapper.find('[data-now="FAILED_POSTS"] a').attributes('href')
      ).toBe(inAccount('social/posts?view=failed'));
    });

    it('have their own lists in an account without Instagram nor Facebook', async () => {
      // The posts of the system do not open there: without this, the numbers
      // would be on the page with no way to what they count.
      answerWith(
        nothing({
          publications: publicationsOf({
            waiting: {
              posts: { scheduled: 1, drafts: 0, failed: 1 },
              stories: NO_STORIES,
            },
            next: [GOOGLE_POST],
            made: { posts: pair(2, 1), stories: pair(0, 0) },
            story_rules: { total: 0, active: 0 },
            files: 0,
          }),
          reviews: reviewsOf(),
          connections: [GOOGLE_PROFILE],
        })
      );
      await open({ modules: WITHOUT_META });

      expect(
        wrapper.find('[data-now="FAILED_POSTS"] a').attributes('href')
      ).toBe(inAccount('google-business/posts?view=failed'));
      expect(wrapper.find('[data-upcoming-item]').attributes('href')).toBe(
        inAccount('google-business/posts/34/edit')
      );
      expect(
        wrapper
          .findAll('[data-upcoming-links] a')
          .map(link => [link.text(), link.attributes('href')])
      ).toEqual([
        [
          'See the scheduled posts (1)',
          inAccount('google-business/posts?view=scheduled'),
        ],
      ]);
      expect(linkOf('made')).toBe(inAccount('google-business/posts'));
      expect(steps()).toEqual([]);
    });

    it('start in the page of Google for an account that never posted', async () => {
      answerWith(
        nothing({
          publications: UNUSED_PUBLICATIONS,
          reviews: reviewsOf(),
          connections: [GOOGLE_PROFILE],
        })
      );
      await open({ modules: WITHOUT_META });

      // Stories, automations and the library are of Instagram and Facebook.
      expect(steps()).toEqual([
        ['FIRST_POST', inAccount('google-business/posts/new')],
      ]);
    });

    it('stay closed to who does not post to Google', async () => {
      // Only administrators post there: for anyone else the server never
      // sends such a post, and the page would give no way in.
      answerWith(
        nothing({
          publications: publicationsOf({ next: [GOOGLE_POST] }),
          connections: [GOOGLE_PROFILE],
        })
      );
      await open({ person: PUBLISHER, modules: WITHOUT_META });

      expect(wrapper.find('[data-upcoming-item]').element.tagName).toBe('DIV');
      expect(wrapper.find('[data-now="FAILED_POSTS"] a').exists()).toBe(false);
      expect(blockOf('made').find('[data-overview-link]').exists()).toBe(false);
    });
  });

  describe('with nothing connected', () => {
    it('tells an administrator what each network would bring and where to connect it', async () => {
      answerWith(
        nothing({ missing: ['instagram', 'facebook', 'google', 'ads'] })
      );
      await open();

      expect(wrapper.find('[data-connections-empty]').text()).toMatch(
        /^No connected profile for you yet\s*Connect a network to see here what needs you and its numbers\.$/
      );
      expect(
        wrapper
          .findAll('[data-connection-offer]')
          .map(offer => [
            offer.attributes('data-connection-offer'),
            ...offer
              .findAll('a')
              .flatMap(link => [link.text(), link.attributes('href')]),
          ])
      ).toEqual([
        [
          'instagram',
          'Connect Instagram',
          inAccount('settings/inboxes/new/instagram'),
        ],
        [
          'facebook',
          'Connect a Page',
          inAccount('settings/inboxes/new/facebook'),
        ],
        ['google', 'Connect Google', inAccount('settings/google-business')],
        [
          'ads',
          'Connect Meta Ads',
          inAccount('settings/meta'),
          'Connect Google Ads',
          inAccount('settings/google-ads'),
        ],
      ]);
      // Nothing above to add to: no "You can also connect".
      expect(wrapper.find('[data-connection-offers] h3').exists()).toBe(false);
      expect(wrapper.find('[data-overview-now]').exists()).toBe(false);
      expect(wrapper.find('[data-overview-period]').exists()).toBe(false);
      expect(wrapper.findAll('[data-connections]')).toHaveLength(1);
      expect(wrapper.find('[data-shortcuts]').exists()).toBe(true);
    });

    it('tells who cannot connect to ask an administrator', async () => {
      answerWith(nothing());
      await open({ person: AGENT });

      expect(wrapper.find('[data-connections-empty]').text()).toContain(
        'Ask an administrator to connect a network or to add you to an inbox that is already connected.'
      );
      expect(wrapper.find('[data-connection-offers]').exists()).toBe(false);
    });
  });

  describe('when the numbers fail', () => {
    it('says so, keeps the areas and tries again when asked', async () => {
      SocialOverviewAPI.get.mockRejectedValueOnce(new Error('Request failed'));
      await open();

      const error = wrapper.find('[data-overview-error]');
      expect(error.attributes('role')).toBe('alert');
      expect(error.text()).toContain(
        'Could not load the overview. The areas keep working.'
      );
      expect(wrapper.find('[data-shortcuts]').exists()).toBe(true);
      expect(wrapper.find('[data-overview-skeleton]').exists()).toBe(false);
      expect(wrapper.find('[data-connections]').exists()).toBe(false);

      answerWith(everything());
      await wrapper.find('[data-overview-retry]').trigger('click');
      await flushPromises();

      expect(SocialOverviewAPI.get).toHaveBeenCalledTimes(2);
      expect(wrapper.find('[data-overview-error]').exists()).toBe(false);
      expect(blocks()).toContain('social');
    });

    it('drops the numbers of a period that could not be replaced', async () => {
      const requests = holdAnswers();
      await open();
      requests[0].answer(everything());
      await flushPromises();
      expect(blocks()).toContain('social');

      await periodButtons()[0].trigger('click');
      await flushPromises();
      requests[1].fail();
      await flushPromises();

      // Never the numbers of 30 days under "7 days".
      expect(wrapper.find('[data-overview-error]').exists()).toBe(true);
      expect(wrapper.find('[data-overview-period]').exists()).toBe(false);
    });
  });

  describe('the period', () => {
    it('comes from the address', async () => {
      answerWith(everything({ period: QUARTER }));
      await open({ address: `${HOME}?days=90` });

      expect(SocialOverviewAPI.get).toHaveBeenCalledWith(
        expect.objectContaining({ days: 90 })
      );
      expect(activePeriod()).toBe('90 days');
      expect(periodButtons().map(button => button.text())).toEqual([
        '7 days',
        '30 days',
        '90 days',
      ]);
    });

    it('falls back to 30 days for a period it does not know', async () => {
      answerWith(everything());
      await open({ address: `${HOME}?days=365` });

      expect(SocialOverviewAPI.get).toHaveBeenCalledWith(
        expect.objectContaining({ days: 30 })
      );
      expect(activePeriod()).toBe('30 days');
    });

    it('goes to the address when picked, keeping the rest of it', async () => {
      answerWith(everything());
      await open({ address: `${HOME}?from=menu` });

      await periodButtons()[0].trigger('click');
      await flushPromises();

      expect(router.currentRoute.value.query).toEqual({
        from: 'menu',
        days: '7',
      });
      expect(SocialOverviewAPI.get).toHaveBeenLastCalledWith(
        expect.objectContaining({ days: 7 })
      );
      expect(activePeriod()).toBe('7 days');

      // 30 days is what the page opens with: it leaves the address.
      await periodButtons()[1].trigger('click');
      await flushPromises();

      expect(router.currentRoute.value.query).toEqual({ from: 'menu' });
      expect(SocialOverviewAPI.get).toHaveBeenCalledTimes(3);
      expect(SocialOverviewAPI.get).toHaveBeenLastCalledWith(
        expect.objectContaining({ days: 30 })
      );
    });

    it('asks nothing when the period picked is the one on the page', async () => {
      answerWith(everything());
      await open();

      await periodButtons()[1].trigger('click');
      await flushPromises();

      expect(SocialOverviewAPI.get).toHaveBeenCalledTimes(1);
    });

    it('keeps the numbers on the page, marked as busy, while the new ones load', async () => {
      const requests = holdAnswers();
      await open();
      requests[0].answer(everything());
      await flushPromises();
      const busy = () =>
        wrapper.find('[data-overview-period] [aria-busy]').attributes();

      expect(busy()['aria-busy']).toBe('false');

      await periodButtons()[2].trigger('click');
      await flushPromises();

      expect(requests.map(request => request.days)).toEqual([30, 90]);
      expect(busy()['aria-busy']).toBe('true');
      expect(busy().class).toContain('opacity-60');
      expect(statOf('social', 'RECEIVED').value).toBe('40');
      expect(wrapper.find('[data-overview-skeleton]').exists()).toBe(false);

      requests[1].answer(
        everything({
          period: QUARTER,
          comments: commentsOf({ received: pair(95, 80) }),
        })
      );
      await flushPromises();

      expect(busy()['aria-busy']).toBe('false');
      expect(busy().class).not.toContain('opacity-60');
      expect(statOf('social', 'RECEIVED').value).toBe('95');
    });

    it('never lets an answer that was dropped reach the page', async () => {
      const requests = holdAnswers();
      await open();

      // Another period is picked before the first answer arrives.
      await router.replace({ query: { days: 7 } });
      await flushPromises();

      expect(requests.map(request => request.days)).toEqual([30, 7]);
      expect(SocialOverviewAPI.get.mock.calls[0][0].signal.aborted).toBe(true);
      // A dropped request is not a failure.
      expect(wrapper.find('[data-overview-error]').exists()).toBe(false);
      expect(wrapper.find('[data-overview-skeleton]').exists()).toBe(true);

      requests[1].answer(
        everything({
          period: { ...PERIOD, days: 7, from: '2027-03-25' },
          comments: commentsOf({ received: pair(9, 4) }),
        })
      );
      await flushPromises();

      expect(statOf('social', 'RECEIVED').value).toBe('9');
      expect(wrapper.find('[data-overview-range]').text()).toContain(
        'the 7 days before'
      );
    });
  });

  describe('when the account changes', () => {
    it('clears the numbers of the other account and loads again', async () => {
      const requests = holdAnswers();
      await open();
      requests[0].answer(everything());
      await flushPromises();
      expect(wrapper.find('[data-overview-now]').exists()).toBe(true);

      await router.push(`/app/accounts/${OTHER_ACCOUNT}/hub/social`);
      await flushPromises();

      expect(requests).toHaveLength(2);
      expect(wrapper.find('[data-overview-skeleton]').exists()).toBe(true);
      expect(wrapper.find('[data-overview-now]').exists()).toBe(false);
      expect(wrapper.find('[data-overview-period]').exists()).toBe(false);
      expect(wrapper.find('[data-connections]').exists()).toBe(false);

      requests[1].answer(nothing());
      await flushPromises();

      expect(wrapper.find('[data-connections-empty]').exists()).toBe(true);
    });
  });

  describe('the connections', () => {
    it('lists every profile behind the numbers and whether it still answers', async () => {
      answerWith(everything());
      await open();

      const rows = wrapper.findAll('[data-connection]');
      expect(
        rows.map(row => [
          row.attributes('data-connection'),
          row
            .find('[data-connection-state]')
            .attributes('data-connection-state'),
        ])
      ).toEqual([
        ['inbox-4', 'reconnect'],
        ['inbox-9', 'ok'],
        ['google-2', 'ok'],
        ['ads-12', 'ok'],
      ]);
      // An inbox also tells the account behind it.
      expect(rows[0].text()).toMatch(
        /^Shop \(Page\)\s*Facebook Page\s*Needs to reconnect$/
      );
      expect(rows[1].text()).toMatch(
        /^Shop \(@shop\)\s*Instagram\s*Connected$/
      );
      expect(rows[2].text()).toMatch(
        /^Shop Downtown\s*Google Business Profile\s*Connected$/
      );
      expect(rows[3].text()).toMatch(
        /^Shop ads\s*Meta ad account\s*Connected$/
      );
      expect(wrapper.find('[data-connection-offers]').exists()).toBe(false);
    });

    it('lets an administrator reconnect an inbox here, and loads again after it', async () => {
      answerWith(everything());
      await open();

      const button = wrapper.findComponent({ name: 'ReconnectButton' });
      expect(
        wrapper.findAllComponents({ name: 'ReconnectButton' })
      ).toHaveLength(1);
      expect(button.props('connection')).toEqual({
        id: 4,
        network: 'facebook',
      });

      await button.trigger('click');
      await flushPromises();

      expect(SocialOverviewAPI.get).toHaveBeenCalledTimes(2);
    });

    it('sends what is not an inbox to the page where it is connected', async () => {
      answerWith(
        everything({
          connections: [
            { ...GOOGLE_PROFILE, state: 'reconnect' },
            { ...AD_ACCOUNT, state: 'reconnect' },
            {
              ...AD_ACCOUNT,
              id: 13,
              network: 'google_ads',
              state: 'reconnect',
            },
          ],
        })
      );
      await open();

      expect(
        wrapper
          .findAll('[data-connection]')
          .map(row => [
            row.attributes('data-connection'),
            row.find('[data-connection-open]').text(),
            row.find('[data-connection-open]').attributes('href'),
          ])
      ).toEqual([
        [
          'google-2',
          'Open the connection',
          inAccount('settings/google-business'),
        ],
        ['ads-12', 'Open the connection', inAccount('settings/meta')],
        ['ads-13', 'Open the connection', inAccount('settings/google-ads')],
      ]);
      expect(
        wrapper.find('[data-now="RECONNECT"] > :first-child').text()
      ).toMatch(/^3\s*connections to reconnect$/);
    });

    it('offers, in a quiet line, what an administrator could still connect', async () => {
      answerWith(everything({ missing: ['google'] }));
      await open();

      const offers = wrapper.find('[data-connection-offers]');
      expect(offers.find('h3').text()).toBe('You can also connect');
      expect(
        offers
          .findAll('[data-connection-offer]')
          .map(offer => offer.attributes('data-connection-offer'))
      ).toEqual(['google']);
      expect(offers.text()).toContain(
        'Google Business Profile: reviews, posts and numbers of the profile.'
      );
      expect(offers.find('a').attributes('href')).toBe(
        inAccount('settings/google-business')
      );
    });
  });
});
