import { flushPromises } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import GoogleBusinessAPI from 'dashboard/api/googleBusiness';
import SocialPublicationsAPI from 'dashboard/api/socialPublications';
import { mountSocialPage, useDialogs } from '../../social/specs/support';
import GooglePostsPage from '../GooglePostsPage.vue';

withFullI18n('pt_BR');
useDialogs();
const alert = vi.hoisted(() => vi.fn());
// The tabs have their own spec.
vi.mock('dashboard/components-next/screenTabs/ScreenTabs.vue', () => ({
  default: { props: ['group'], template: '<nav />' },
}));
vi.mock('dashboard/composables', async importOriginal => ({
  ...(await importOriginal()),
  useAlert: alert,
}));

const NOW = Date.UTC(2026, 11, 28, 15);
const profile = (id, name) => ({
  id,
  name,
  account: name,
  label: `Google (${name})`,
  network: 'google',
  can_publish: true,
});
const PROFILES = [profile(5, 'Loja Centro'), profile(6, 'Loja Norte')];
const post = (name, attributes = {}) => ({
  name,
  topic: 'standard',
  text: `Texto de ${name}`,
  state: 'live',
  created_at: NOW / 1000 - 3600,
  scheduled_at: null,
  permalink: `https://local.google.com/${name}`,
  photo_url: null,
  action: null,
  action_url: null,
  title: null,
  starts_at: null,
  ends_at: null,
  coupon: null,
  redeem_url: null,
  terms: null,
  ...attributes,
});
const publication = (id, attributes = {}) => ({
  id,
  caption: `Feita aqui ${id}`,
  link: null,
  google_post: { topic: 'standard' },
  status: 'publishing',
  scheduled_at: null,
  updated_at: NOW / 1000,
  editable: false,
  files: [],
  targets: [
    { id: 70, network: 'google', google_profile_id: 5, status: 'waiting' },
  ],
  ...attributes,
});
const live = (posts, token = null) => ({
  data: { payload: posts, meta: { next_page_token: token } },
});
const made = (publications = [], profiles = PROFILES) => ({
  data: {
    payload: publications,
    meta: {
      next_page: null,
      timezone: 'America/Sao_Paulo',
      counts: { scheduled: 1, draft: 2, failed: 0, published: 3 },
      inboxes: [],
      google_profiles: profiles,
    },
  },
});

let page;
const open = async query => {
  page = await mountSocialPage(GooglePostsPage, 'google_business_posts', query);
};
const cards = () => page.allByTest('google-post');

describe('GooglePostsPage', () => {
  beforeEach(() => {
    vi.useFakeTimers({ toFake: ['Date'], now: NOW });
    alert.mockReset();
    vi.spyOn(SocialPublicationsAPI, 'get')
      .mockReset()
      .mockResolvedValue(made());
    vi.spyOn(GoogleBusinessAPI, 'getPosts')
      .mockReset()
      .mockResolvedValue(live([post('a')]));
  });
  afterEach(() => {
    page.wrapper.unmount();
    vi.useRealTimers();
  });

  it('shows what is on Google now, page by page', async () => {
    GoogleBusinessAPI.getPosts
      .mockResolvedValueOnce(
        live(
          [
            post('a', {
              topic: 'event',
              title: 'Inauguração',
              starts_at: '2027-01-02T09:00',
              ends_at: '2027-01-03',
              action: 'book',
              action_url: 'https://loja.example/',
            }),
            post('b', { state: 'rejected', text: null }),
          ],
          'next'
        )
      )
      .mockResolvedValueOnce(live([post('c')]));
    await open();
    expect(GoogleBusinessAPI.getPosts).toHaveBeenCalledTimes(1);
    expect(GoogleBusinessAPI.getPosts.mock.lastCall[0]).toBe(5);
    const [event, refused] = cards().map(card => card.text());
    expect(event).toContain('No ar');
    expect(event).toContain('Evento');
    expect(event).toMatch(/De 2 de jan.* 09:00 até 3 de jan\. de 2027/);
    expect(event).toContain('Reservar');
    expect(refused).toContain('Recusada pelo Google');
    expect(refused).toContain('Publicação sem texto');

    await page.byTest('more-google-posts').trigger('click');
    await flushPromises();
    expect(GoogleBusinessAPI.getPosts.mock.lastCall).toEqual([
      5,
      { pageToken: 'next', signal: expect.any(AbortSignal) },
    ]);
    expect(cards()).toHaveLength(3);
    expect(page.byTest('more-google-posts').exists()).toBe(false);
  });

  it('changes the profile, that is kept for a new one', async () => {
    await open();
    await page.wrapper.find('select').setValue(6);
    await flushPromises();
    expect(GoogleBusinessAPI.getPosts.mock.lastCall[0]).toBe(6);
    await page.byTest('new-publication').trigger('click');
    await flushPromises();
    expect(page.router.currentRoute.value).toMatchObject({
      name: 'google_business_posts_new',
      query: { profile: '6' },
    });
  });

  it('has above what is on its way', async () => {
    SocialPublicationsAPI.get.mockResolvedValue(
      made([publication(1), publication(2, { status: 'scheduled' })])
    );
    await open();
    expect(SocialPublicationsAPI.get.mock.lastCall[0]).toMatchObject({
      google: true,
      status: 'scheduled',
    });
    expect(page.allByTest('publication')).toHaveLength(1);
    expect(page.byTest('publication').text()).toContain('Publicando');
  });

  it('has the drafts apart, without asking Google', async () => {
    await open({ view: 'draft' });
    expect(SocialPublicationsAPI.get.mock.lastCall[0]).toMatchObject({
      google: true,
      status: 'draft',
    });
    expect(GoogleBusinessAPI.getPosts).not.toHaveBeenCalled();
    expect(page.wrapper.text()).toContain('Nenhum rascunho.');
  });

  it('changes a draft and keeps the profile that was open', async () => {
    const draft = publication(1, { status: 'draft', editable: true });
    SocialPublicationsAPI.get.mockResolvedValue(made([draft]));
    await open({ view: 'draft', profile: 6 });
    await page.byTest('publication').trigger('click');
    await flushPromises();
    await page.byTest('edit-publication').trigger('click');
    await flushPromises();
    expect(page.router.currentRoute.value).toMatchObject({
      name: 'google_business_posts_edit',
      query: { profile: '6' },
    });
  });

  it('says why Google did not answer and tries again', async () => {
    GoogleBusinessAPI.getPosts.mockRejectedValueOnce({
      response: { data: { message: 'O login do Google caiu.' } },
    });
    await open();
    expect(page.wrapper.find('[role="alert"]').text()).toBe(
      'O login do Google caiu.'
    );
    await page.wrapper
      .findAll('button')
      .find(button => button.text().includes('Tentar'))
      .trigger('click');
    await flushPromises();
    expect(cards()).toHaveLength(1);
  });

  it('leads to the connection without a profile', async () => {
    SocialPublicationsAPI.get.mockResolvedValue(made([], []));
    await open();
    expect(GoogleBusinessAPI.getPosts).not.toHaveBeenCalled();
    await page
      .byTest('google-posts-no-profile')
      .find('button')
      .trigger('click');
    await flushPromises();
    expect(page.router.currentRoute.value.name).toBe(
      'google_business_settings'
    );
  });
});
