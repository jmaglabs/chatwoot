import { flushPromises } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import SocialPostsAPI from 'dashboard/api/socialPosts';
import SocialPublicationsAPI from 'dashboard/api/socialPublications';
import { usePolicy } from 'dashboard/composables/usePolicy';
import PostsPage from '../PostsPage.vue';
import { mountSocialPage, useDialogs } from './support';

withFullI18n('pt_BR');
useDialogs();
// The tabs have their own spec.
vi.mock('dashboard/components-next/screenTabs/ScreenTabs.vue', () => ({
  default: { props: ['group'], template: '<nav />' },
}));
vi.mock('dashboard/composables/usePolicy');
vi.mock('dashboard/helper/DOMHelpers', async importOriginal => ({
  ...(await importOriginal()),
  loadScript: () => Promise.resolve(),
}));

const INBOXES = [
  {
    id: 3,
    name: 'Loja',
    username: 'loja',
    account: '@loja',
    label: 'Loja (@loja)',
    network: 'instagram',
  },
  {
    id: 5,
    name: 'Facebook',
    username: null,
    account: 'Loja Azul',
    label: 'Facebook (Loja Azul)',
    network: 'facebook',
  },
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
const target = (attributes = {}) => ({
  id: 70,
  inbox_id: 3,
  name: 'Loja',
  account: '@loja',
  label: 'Loja (@loja)',
  network: 'instagram',
  status: 'waiting',
  permalink: null,
  published_at: null,
  error: null,
  ...attributes,
});
const publication = (id, attributes = {}) => ({
  id,
  caption: `Feita aqui ${id}`,
  link: null,
  image_format: 'original',
  status: 'scheduled',
  scheduled_at: at(12, 30, 21),
  updated_at: at(12, 28),
  created_by: 'Ana Teste',
  editable: true,
  files: [],
  targets: [target()],
  ...attributes,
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

const publicationsAnswer = (payload = [], meta = {}) =>
  answer(payload, {
    counts: { scheduled: 1, draft: 2, failed: 0 },
    ...meta,
  });
const confirm = async () => {
  await page.wrapper
    .findAll('dialog[open]')
    .at(-1)
    .find('form')
    .trigger('submit');
  await flushPromises();
};

describe('PostsPage', () => {
  beforeEach(() => {
    ['get', 'show', 'act', 'delete'].forEach(name =>
      vi.spyOn(SocialPublicationsAPI, name).mockReset().mockResolvedValue({})
    );
    SocialPublicationsAPI.get.mockResolvedValue(publicationsAnswer());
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
    expect(page.wrapper.findAll('option').map(item => item.text())).toEqual([
      'Todas as redes',
      'Loja (@loja)',
      'Facebook (Loja Azul)',
    ]);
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
    SocialPublicationsAPI.get.mockResolvedValue(
      publicationsAnswer([], { inboxes: [] })
    );
    await open();
    expect(page.wrapper.text()).toContain('Nenhuma rede social conectada');
    page.wrapper.unmount();

    SocialPublicationsAPI.get.mockResolvedValue(publicationsAnswer());
    SocialPostsAPI.get.mockRejectedValue(new Error());
    await open();
    expect(page.wrapper.text()).toContain(
      'Não foi possível carregar as publicações.'
    );
  });

  describe('what was made here', () => {
    const openFirst = async (attributes, view = attributes.status) => {
      SocialPublicationsAPI.get.mockResolvedValue(
        publicationsAnswer([publication(1, attributes)])
      );
      await open({ view });
      await page.byTest('publication').trigger('click');
      return page.byTest('publication-details');
    };

    it('lists what is scheduled, with the time of the account, and more on request', async () => {
      SocialPublicationsAPI.get
        .mockResolvedValueOnce(
          publicationsAnswer([publication(1)], { next_page: 2 })
        )
        .mockResolvedValueOnce(publicationsAnswer([publication(2)]));
      await open({ view: 'scheduled' });
      expect(SocialPublicationsAPI.get.mock.lastCall[0]).toMatchObject({
        status: 'scheduled',
      });
      expect(SocialPostsAPI.get).not.toHaveBeenCalled();
      const text = page.byTest('publication').text();
      expect(text).toContain('Agendada');
      expect(text).toMatch(/Sai em .*30.*18:00/);
      await page.byTest('more-publications').trigger('click');
      await flushPromises();
      expect(SocialPublicationsAPI.get.mock.lastCall[0]).toMatchObject({
        page: 2,
      });
      expect(page.allByTest('publication')).toHaveLength(2);
      expect(page.byTest('more-publications').exists()).toBe(false);
    });

    it('says that a group is empty and that it did not load', async () => {
      await open({ view: 'draft' });
      expect(page.wrapper.text()).toContain('Nenhum rascunho.');
      page.wrapper.unmount();
      SocialPublicationsAPI.get.mockRejectedValue(new Error());
      await open({ view: 'draft' });
      expect(page.wrapper.text()).toContain(
        'Não foi possível carregar as publicações.'
      );
    });

    it('cancels what is scheduled, and goes to its form', async () => {
      await openFirst({ status: 'scheduled' });
      await page.byTest('cancel-publication').trigger('click');
      await flushPromises();
      expect(SocialPublicationsAPI.act).toHaveBeenCalledWith(
        1,
        'cancel',
        undefined
      );
      expect(SocialPublicationsAPI.get).toHaveBeenCalledTimes(2);

      await page.byTest('publication').trigger('click');
      await page.byTest('edit-publication').trigger('click');
      await flushPromises();
      expect(page.router.currentRoute.value).toMatchObject({
        name: 'social_posts_edit',
        params: { publicationId: '1' },
      });
    });

    it.each([
      ['data:text/html,x', undefined],
      ['https://example.com/a', 'https://example.com/a'],
    ])('opens the link %s only as a web address', async (link, href) => {
      const details = await openFirst({ status: 'draft', link });
      const shown = details.findAll('a').find(a => a.text() === link);
      expect(shown.attributes('href')).toBe(href);
    });

    it('publishes and deletes only after a confirmation', async () => {
      await openFirst({ status: 'draft', scheduled_at: null });
      await page.byTest('publish-now').trigger('click');
      expect(page.wrapper.text()).toContain('Vai sair em: Loja (@loja).');
      expect(SocialPublicationsAPI.act).not.toHaveBeenCalled();
      await confirm();
      expect(SocialPublicationsAPI.act).toHaveBeenCalledWith(
        1,
        'publish',
        undefined
      );

      await page.byTest('publication').trigger('click');
      await page.byTest('delete-publication').trigger('click');
      expect(SocialPublicationsAPI.delete).not.toHaveBeenCalled();
      await confirm();
      expect(SocialPublicationsAPI.delete).toHaveBeenCalledWith(1);
    });

    it('says why it failed and tries again', async () => {
      const error = {
        kind: 'login',
        title: 'O acesso do Instagram venceu.',
        help: 'Reconecte o Instagram.',
      };
      const details = await openFirst({
        status: 'failed',
        targets: [target({ status: 'failed', error })],
      });
      expect(page.byTest('publication').text()).toContain(error.title);
      expect(details.text()).toContain(error.help);
      await page.byTest('retry-publication').trigger('click');
      await flushPromises();
      expect(SocialPublicationsAPI.act).toHaveBeenCalledWith(
        1,
        'retry',
        undefined
      );
    });

    it('never sends again by itself what may be out', async () => {
      await openFirst({
        status: 'failed',
        editable: false,
        targets: [target({ status: 'unconfirmed' })],
      });
      expect(page.byTest('retry-publication').exists()).toBe(false);
      expect(page.byTest('edit-publication').exists()).toBe(false);
      await page.byTest('send-again').trigger('click');
      expect(page.wrapper.text()).toContain('ela vai sair duas vezes');
      expect(SocialPublicationsAPI.act).not.toHaveBeenCalled();
      await confirm();
      expect(SocialPublicationsAPI.act).toHaveBeenLastCalledWith(1, 'retry', {
        target_id: 70,
      });

      await page.byTest('publication').trigger('click');
      await page.byTest('confirm-sent').trigger('click');
      await flushPromises();
      expect(SocialPublicationsAPI.act).toHaveBeenLastCalledWith(1, 'confirm', {
        target_id: 70,
      });
    });

    it('shows in the list what is on its way until it is out', async () => {
      vi.useRealTimers();
      vi.useFakeTimers({ now: Date.UTC(2026, 11, 28, 15) });
      const goingOut = publication(1, { status: 'publishing' });
      SocialPublicationsAPI.get.mockResolvedValueOnce(
        publicationsAnswer([goingOut])
      );
      SocialPublicationsAPI.show
        .mockResolvedValueOnce({ data: { payload: goingOut } })
        .mockResolvedValueOnce({
          data: { payload: { ...goingOut, status: 'published' } },
        });
      await open();
      expect(page.byTest('publication').text()).toContain('Publicando');
      await vi.advanceTimersByTimeAsync(5000);
      expect(page.byTest('publication').exists()).toBe(true);
      await vi.advanceTimersByTimeAsync(5000);
      await flushPromises();
      expect(SocialPublicationsAPI.show).toHaveBeenCalledTimes(2);
      expect(page.byTest('publication').exists()).toBe(false);
      expect(SocialPostsAPI.get).toHaveBeenCalledTimes(2);
    });
  });

  describe('a profile of Google', () => {
    const profiles = {
      google_profiles: [
        {
          id: 3, // the same id as an inbox
          name: 'Loja Centro',
          account: 'Loja Centro',
          label: 'Google (Loja Centro)',
          network: 'google',
          can_publish: true,
        },
      ],
    };
    const toGoogle = target({
      inbox_id: null,
      google_profile_id: 3,
      network: 'google',
      name: 'Loja Centro',
      status: 'published',
    });
    const event = publication(8, {
      caption: '',
      google_post: { topic: 'event', title: 'Inauguração' },
      status: 'published',
      scheduled_at: at(12, 1),
      published_at: at(12, 15),
      targets: [toGoogle],
    });
    beforeEach(() => {
      SocialPublicationsAPI.get.mockResolvedValue(
        publicationsAnswer([event], profiles)
      );
    });

    it('shows what went out from here, and not the posts of the other networks', async () => {
      await open();
      await page.wrapper.find('select').setValue('google-3');
      await flushPromises();
      expect(page.router.currentRoute.value.query).toEqual({ google: '3' });
      expect(SocialPublicationsAPI.get.mock.lastCall[0]).toMatchObject({
        google_profile_id: 3,
        inbox_id: undefined,
        status: 'published',
      });
      expect(captions()).toEqual([]);
      expect(page.byTest('publication').text()).toContain('Inauguração');
      expect(page.wrapper.find('a').attributes('href')).toContain(
        'google-business/posts?profile=3'
      );
      // Back to all: the posts come again.
      await page.wrapper.find('select').setValue('all');
      await flushPromises();
      expect(captions()).toHaveLength(2);
    });

    it('shows on the calendar the day it went out', async () => {
      await open({ view: 'calendar', month: '2026-12', google: '3' });
      expect(SocialPostsAPI.get).not.toHaveBeenCalled();
      expect(
        page.wrapper
          .find('[data-day="2026-12-15"] [data-testid="calendar-post"]')
          .attributes('aria-label')
      ).toBe('Inauguração');
    });

    it('is enough to post, without another network', async () => {
      SocialPostsAPI.get.mockResolvedValue(answer([], { inboxes: [] }));
      SocialPublicationsAPI.get.mockResolvedValue(
        publicationsAnswer([], { ...profiles, inboxes: [] })
      );
      await open();
      expect(page.byTest('new-publication').exists()).toBe(true);
    });

    it('goes to the form of Google', async () => {
      const draft = {
        ...event,
        status: 'draft',
        targets: [{ ...toGoogle, status: 'waiting' }],
      };
      SocialPublicationsAPI.get.mockResolvedValue(
        publicationsAnswer([draft], profiles)
      );
      await open({ view: 'draft' });
      await page.byTest('publication').trigger('click');
      expect(page.byTest('publication-details').text()).toContain(
        'Inauguração'
      );
      await page.byTest('edit-publication').trigger('click');
      await flushPromises();
      expect(page.router.currentRoute.value).toMatchObject({
        name: 'google_business_posts_edit',
        params: { publicationId: '8' },
      });
    });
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

    it('has on the same day what is out and what is going out', async () => {
      SocialPostsAPI.get.mockResolvedValue(answer([post(1, at(12, 30, 13))]));
      SocialPublicationsAPI.get.mockResolvedValue(
        publicationsAnswer([publication(1)])
      );
      await open({ view: 'calendar' });
      expect(SocialPublicationsAPI.get.mock.lastCall[0]).toMatchObject({
        month: '2026-12',
      });
      expect(dayOf('2026-12-30').find('button').attributes('aria-label')).toBe(
        'quarta-feira, 30 de dezembro: 2 publicações'
      );
      expect(captions()).toEqual(['Publicação 1']);
      await page.byTest('publication').trigger('click');
      expect(page.byTest('publication-details').text()).toContain(
        'Feita aqui 1'
      );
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
