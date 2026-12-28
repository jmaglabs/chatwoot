import { flushPromises } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import SocialPostsAPI from 'dashboard/api/socialPosts';
import { usePolicy } from 'dashboard/composables/usePolicy';
import PostsPage from '../PostsPage.vue';
import { mountSocialPage, useDialogs } from './support';

withFullI18n('pt_BR');
useDialogs();
vi.mock('dashboard/composables/usePolicy');
vi.mock('dashboard/helper/DOMHelpers', async importOriginal => ({
  ...(await importOriginal()),
  loadScript: () => Promise.resolve(),
}));

const INBOXES = [
  { id: 3, name: 'Loja', username: 'loja', network: 'instagram' },
  { id: 5, name: 'Facebook', username: null, network: 'facebook' },
];
const at = (month, day, hour = 12) =>
  Date.UTC(2026, month - 1, day, hour) / 1000;
const post = (id, postedAt, attributes = {}) => ({
  id,
  inbox_id: 3,
  network: 'instagram',
  caption: `Publicação ${id}`,
  permalink: `https://www.instagram.com/p/${id}/`,
  thumbnail_url: null,
  posted_at: postedAt,
  comments_count: 2,
  like_count: null,
  ...attributes,
});

const answer = (payload, meta = {}) => ({
  data: {
    payload,
    meta: {
      next_page: null,
      timezone: 'America/Sao_Paulo',
      inboxes: INBOXES,
      ...meta,
    },
  },
});
const synced = (payload = [], after = null) => ({
  data: { payload, meta: { after } },
});

let page;
const open = async (query, { canSeeComments = true } = {}) => {
  usePolicy.mockReturnValue({
    can: () => true,
    checkPermissions: () => canSeeComments,
  });
  page = await mountSocialPage(PostsPage, 'social_posts', query);
  return page;
};
const captions = () =>
  page
    .allByTest('social-post')
    .map(row => row.text().match(/Publicação \d+/)[0]);

describe('PostsPage', () => {
  beforeEach(() => {
    vi.useFakeTimers({ toFake: ['Date'], now: Date.UTC(2026, 11, 28, 15) });
    vi.spyOn(SocialPostsAPI, 'get').mockReset();
    vi.spyOn(SocialPostsAPI, 'sync').mockReset();
    SocialPostsAPI.get.mockResolvedValue(
      answer([post(1, at(12, 20)), post(2, at(12, 10))])
    );
    SocialPostsAPI.sync.mockResolvedValue(synced());
  });
  afterEach(() => {
    page.wrapper.unmount();
    vi.useRealTimers();
  });

  it('shows the posts of both networks, the newest first, with what came from them', async () => {
    SocialPostsAPI.sync.mockImplementation(async ({ inbox_id: inboxId }) =>
      inboxId === 5
        ? synced([post(9, at(12, 27), { inbox_id: 5, network: 'facebook' })])
        : synced([post(1, at(12, 20))])
    );
    await open();
    expect(captions()).toEqual([
      'Publicação 9',
      'Publicação 1',
      'Publicação 2',
    ]);
    expect(page.allByTest('social-post')[0].text()).toContain('Facebook');
    expect(page.allByTest('social-post')[1].text()).toContain('2 comentários');
    expect(page.byTest('social-more-posts').exists()).toBe(false);
  });

  it('asks only for the chosen network and keeps it in the address', async () => {
    await open();
    SocialPostsAPI.sync.mockClear();
    await page.wrapper
      .find('[data-testid="social-inbox"] select, select')
      .setValue(5);
    await flushPromises();
    expect(page.router.currentRoute.value.query.inbox).toBe('5');
    expect(SocialPostsAPI.get.mock.lastCall[0]).toMatchObject({ inbox_id: 5 });
    // Read a moment ago: the network is not asked again.
    expect(SocialPostsAPI.sync).not.toHaveBeenCalled();
  });

  it('goes on from what Chatwoot keeps to the older pages of the network', async () => {
    SocialPostsAPI.get
      .mockResolvedValueOnce(answer([post(1, at(12, 20))], { next_page: 2 }))
      .mockResolvedValueOnce(answer([post(2, at(12, 10))]));
    SocialPostsAPI.sync.mockImplementation(
      async ({ inbox_id: inboxId, after }) => {
        if (inboxId === 5) return synced();
        return after ? synced([post(3, at(11, 1))]) : synced([], 'older');
      }
    );
    await open();
    await page.byTest('social-more-posts').trigger('click');
    await flushPromises();
    expect(SocialPostsAPI.get.mock.lastCall[0]).toMatchObject({ page: 2 });

    await page.byTest('social-more-posts').trigger('click');
    await flushPromises();
    expect(SocialPostsAPI.sync.mock.lastCall[0]).toMatchObject({
      inbox_id: 3,
      after: 'older',
    });
    expect(captions()).toHaveLength(3);
    expect(page.byTest('social-more-posts').exists()).toBe(false);
  });

  it('says why a network did not answer, keeps the rest and tries again', async () => {
    SocialPostsAPI.sync.mockImplementation(async ({ inbox_id: inboxId }) => {
      if (inboxId === 3) return synced();
      throw Object.assign(new Error(), {
        response: { data: { error: 'O Facebook não respondeu.' } },
      });
    });
    await open();
    expect(page.wrapper.text()).toContain('O Facebook não respondeu.');
    expect(captions()).toHaveLength(2);

    SocialPostsAPI.sync.mockResolvedValue(synced());
    await page.wrapper
      .findAll('button')
      .find(button => button.text().includes('Tentar'))
      .trigger('click');
    await flushPromises();
    expect(SocialPostsAPI.sync.mock.lastCall[0]).toMatchObject({ inbox_id: 5 });
    expect(page.wrapper.text()).not.toContain('O Facebook não respondeu.');
  });

  describe('trying one network again', () => {
    const refusal = text =>
      Object.assign(new Error(), { response: { data: { error: text } } });
    const waiting = () => {
      const calls = [];
      SocialPostsAPI.sync.mockImplementation(
        ({ inbox_id: inboxId, signal }) =>
          new Promise((resolve, reject) => {
            calls.push({ inboxId, resolve, reject });
            signal.addEventListener('abort', () =>
              reject(new DOMException('', 'AbortError'))
            );
          })
      );
      return calls;
    };
    const retryButtons = () =>
      page.wrapper
        .findAll('button')
        .filter(button => button.text().includes('Tentar'));

    it('lets the reading of the other go on', async () => {
      const calls = waiting();
      await open();
      calls.find(({ inboxId }) => inboxId === 5).reject(refusal('Caiu.'));
      await flushPromises();
      await retryButtons()[0].trigger('click');
      calls
        .find(({ inboxId }) => inboxId === 3)
        .resolve(synced([post(9, at(12, 27))]));
      await flushPromises();
      expect(captions()).toContain('Publicação 9');
      calls.at(-1).resolve(synced([post(8, at(12, 26), { inbox_id: 5 })]));
      await flushPromises();
      expect(captions()).toContain('Publicação 8');
      expect(page.wrapper.text()).not.toContain('Caiu.');
    });

    it('works for both at the same time', async () => {
      const calls = waiting();
      await open();
      calls.forEach(({ reject }) => reject(refusal('Caiu.')));
      await flushPromises();
      const buttons = retryButtons();
      expect(buttons).toHaveLength(2);
      await buttons[0].trigger('click');
      await buttons[1].trigger('click');
      calls.slice(2).forEach(({ resolve }) => resolve(synced()));
      await flushPromises();
      expect(retryButtons()).toHaveLength(0);
    });
  });

  it('opens the post and goes to its comments', async () => {
    await open();
    await page.allByTest('social-post')[0].trigger('click');
    const details = page.byTest('post-details');
    expect(details.text()).toContain('Publicação 1');
    expect(details.find('a').attributes()).toMatchObject({
      href: 'https://www.instagram.com/p/1/',
      rel: 'noopener noreferrer',
    });
    expect(details.find('a').text()).toBe('Ver no Instagram');
    await page.byTest('open-comments').trigger('click');
    await flushPromises();
    expect(page.router.currentRoute.value).toMatchObject({
      name: 'instagram_comments',
      query: { inbox: '3', post: '1' },
    });
  });

  it('has no way to the comments for who may not see them', async () => {
    await open({}, { canSeeComments: false });
    await page.allByTest('social-post')[0].trigger('click');
    expect(page.byTest('post-details').exists()).toBe(true);
    expect(page.byTest('open-comments').exists()).toBe(false);
  });

  it('says what to do without a social network, and when the list does not load', async () => {
    SocialPostsAPI.get.mockResolvedValue(answer([], { inboxes: [] }));
    await open();
    expect(page.wrapper.text()).toContain('Nenhuma rede social conectada');
    page.wrapper.unmount();

    SocialPostsAPI.get.mockRejectedValue(new Error());
    await open();
    expect(page.wrapper.text()).toContain(
      'Não foi possível carregar as publicações.'
    );
  });

  describe('calendar', () => {
    const dayOf = day => page.wrapper.find(`[data-day="${day}"]`);

    it('puts each post on its day in the timezone of the account', async () => {
      SocialPostsAPI.get.mockResolvedValue(
        // 2 h UTC of the 21st is still the 20th in São Paulo.
        answer([post(1, at(12, 21, 2)), post(2, at(12, 10))])
      );
      await open({ view: 'calendar' });
      expect(SocialPostsAPI.get.mock.lastCall[0]).toMatchObject({
        month: '2026-12',
      });
      expect(page.byTest('month-title').text()).toBe('dezembro de 2026');
      const button = dayOf('2026-12-20').find('[data-testid="calendar-day"]');
      expect(button.attributes('aria-label')).toBe(
        'domingo, 20 de dezembro: 1 publicação'
      );
      expect(dayOf('2026-12-21').find('button').exists()).toBe(false);
      // The last day with posts is open, until another is chosen.
      expect(captions()).toEqual(['Publicação 1']);
      await dayOf('2026-12-10').find('button').trigger('click');
      expect(captions()).toEqual(['Publicação 2']);
    });

    it('goes back in the network only until the month is whole', async () => {
      SocialPostsAPI.sync.mockImplementation(
        async ({ inbox_id: inboxId, after }) => {
          if (inboxId === 5) return synced();
          if (!after) return synced([post(1, at(12, 20))], 'p2');
          return after === 'p2'
            ? synced([post(4, at(11, 15))], 'p3')
            : synced([post(5, at(10, 15))], 'p4');
        }
      );
      await open({ view: 'calendar' });
      const pagesOf = () =>
        SocialPostsAPI.sync.mock.calls
          .map(([params]) => params)
          .filter(params => params.inbox_id === 3)
          .map(params => params.after);
      expect(pagesOf()).toEqual([undefined, 'p2']);

      await page.byTest('previous-month').trigger('click');
      await flushPromises();
      expect(page.router.currentRoute.value.query.month).toBe('2026-11');
      expect(pagesOf()).toEqual([undefined, 'p2', 'p3']);
      expect(captions()).toEqual(['Publicação 4']);
    });

    it('goes on after a page of the network without posts', async () => {
      SocialPostsAPI.sync.mockImplementation(
        async ({ inbox_id: inboxId, after }) => {
          if (inboxId === 5) return synced();
          return after ? synced([post(1, at(12, 20))]) : synced([], 'p2');
        }
      );
      await open({ view: 'calendar' });
      expect(captions()).toEqual(['Publicação 1']);
    });

    it('does not call the month empty while a network may have more of it', async () => {
      SocialPostsAPI.get.mockResolvedValue(answer([]));
      SocialPostsAPI.sync.mockImplementation(
        async ({ inbox_id: inboxId, after = 0 }) =>
          inboxId === 5 ? synced() : synced([], after + 1)
      );
      await open({ view: 'calendar', month: '2026-03' });
      expect(page.wrapper.text()).not.toContain('Nenhuma publicação neste mês');
      expect(page.byTest('social-more-posts').exists()).toBe(true);
    });

    it('says that the month is empty', async () => {
      SocialPostsAPI.get.mockResolvedValue(answer([]));
      await open({ view: 'calendar', month: '2026-03' });
      expect(page.wrapper.text()).toContain('Nenhuma publicação neste mês.');
      await page.byTest('this-month').trigger('click');
      await flushPromises();
      expect(page.router.currentRoute.value.query.month).toBe('2026-12');
    });
  });
});
