import { DOMWrapper, flushPromises } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import SocialConnectionsAPI from 'dashboard/api/socialConnections';
import SocialFilesAPI from 'dashboard/api/socialFiles';
import SocialPublicationsAPI from 'dashboard/api/socialPublications';
import { usePolicy } from 'dashboard/composables/usePolicy';
import ComposePage from '../ComposePage.vue';
import { mountSocialPage, useDialogs } from './support';

withFullI18n('pt_BR');
useDialogs();
vi.mock('dashboard/composables/usePolicy');
vi.mock('dashboard/composables', async importOriginal => ({
  ...(await importOriginal()),
  useAlert: vi.fn(),
}));

const FACEBOOK = {
  id: 5,
  name: 'Facebook',
  username: null,
  account: 'Loja Azul',
  label: 'Facebook (Loja Azul)',
  network: 'facebook',
  can_publish: true,
};
const profile = (id, name, canPublish = true) => ({
  id,
  name,
  username: null,
  account: name,
  label: `Google (${name})`,
  network: 'google',
  can_publish: canPublish,
});
const CENTER = profile(5, 'Loja Centro'); // the same id as the inbox
const NORTH = profile(6, 'Loja Norte');
const photo = {
  id: 1,
  name: 'foto.jpg',
  kind: 'image',
  width: 1080,
  height: 1350,
  url: '/files/1',
  thumbnail_url: '/files/1/thumb',
};
const EVENT = {
  topic: 'event',
  title: 'Inauguração',
  starts_at: '2027-01-02T09:00',
  ends_at: '2027-01-02T18:00',
};
const publication = (attributes = {}) => ({
  id: 9,
  caption: 'Venha',
  link: null,
  image_format: 'original',
  google_post: EVENT,
  status: 'draft',
  scheduled_at: null,
  editable: true,
  files: [photo],
  targets: [
    { id: 70, network: 'google', google_profile_id: 5, status: 'waiting' },
  ],
  ...attributes,
});

let page;
const connect = (profiles, inboxes = [FACEBOOK]) =>
  SocialConnectionsAPI.get.mockResolvedValue({
    data: {
      payload: inboxes,
      google_profiles: profiles,
      meta: { timezone: 'America/Sao_Paulo' },
    },
  });
const openGeneral = async () => {
  page = await mountSocialPage(ComposePage, 'social_posts_new');
};
const openGoogle = async (query = {}) => {
  page = await mountSocialPage(
    ComposePage,
    'google_business_posts_new',
    query,
    {},
    { onlyGoogle: true }
  );
};
const edit = async edited => {
  SocialPublicationsAPI.show.mockResolvedValue({ data: { payload: edited } });
  page = await mountSocialPage(
    ComposePage,
    'google_business_posts_edit',
    {},
    { publicationId: edited.id },
    { onlyGoogle: true }
  );
};
const networks = () => page.wrapper.findAll('input[type="checkbox"]');
const chosen = () => networks().map(({ element }) => element.checked);
const caption = () => page.wrapper.find('#social-caption');
const action = () => page.wrapper.find('#google-action');
const topic = async index => {
  await page.wrapper.findAll('input[type="radio"]')[index].setValue();
};
const field = name => {
  const found = page.byTest(name);
  return found.element?.tagName === 'INPUT' ? found : found.find('input');
};
const preview = () => page.byTest('post-preview').text();
const saveDraft = async () => {
  await page.byTest('save-draft').trigger('click');
  await flushPromises();
  return SocialPublicationsAPI.create.mock.lastCall[0];
};
const publish = async () => {
  await page.wrapper.find('form').trigger('submit');
  await new DOMWrapper(document.body)
    .find('dialog[open] form')
    .trigger('submit');
  await flushPromises();
};
const place = () => page.router.currentRoute.value;

describe('ComposePage for Google Business', () => {
  beforeEach(() => {
    usePolicy.mockReturnValue({ checkPermissions: () => true });
    ['create', 'update', 'show'].forEach(name =>
      vi
        .spyOn(SocialPublicationsAPI, name)
        .mockReset()
        .mockResolvedValue({ data: { payload: publication() } })
    );
    vi.spyOn(SocialConnectionsAPI, 'get').mockReset();
    vi.spyOn(SocialFilesAPI, 'get')
      .mockReset()
      .mockResolvedValue({
        data: {
          payload: [photo],
          meta: { total: 1, per_page: 24, limits: {} },
        },
      });
    connect([CENTER, NORTH]);
  });
  afterEach(() => page.wrapper.unmount());

  describe('with the other networks', () => {
    it('goes to Google only when the person says so', async () => {
      await openGeneral();
      expect(chosen()).toEqual([true, false, false]);
      expect(action().exists()).toBe(false);
      await networks()[1].setValue(true);
      await caption().setValue('Chegou o verão');
      expect(page.wrapper.text()).toContain('14 de 1.500 caracteres');
      expect(await saveDraft()).toMatchObject({
        inbox_ids: [5],
        google_profile_ids: [5],
        google_post: { topic: 'standard', action: '' },
      });
      expect(place().name).toBe('social_posts');
    });

    it('turns the link into a button, unless another one is chosen', async () => {
      await openGeneral();
      await networks()[1].setValue(true);
      await page.wrapper
        .find('input[type="url"]')
        .setValue('https://loja.example/verao');
      const tabs = page.byTest('post-preview').findAll('[role="tab"], button');
      await tabs.find(tab => tab.text().includes('Centro')).trigger('click');
      expect(preview()).toContain('Saiba mais');
      await action().setValue('call');
      expect(preview()).toContain('Ligar agora');
      expect(preview()).not.toContain('Saiba mais');
    });

    it('tells the networks apart in the preview when the name is the same', async () => {
      connect(
        [CENTER],
        [{ ...FACEBOOK, id: 3, name: 'Loja Centro' }, FACEBOOK]
      );
      await openGeneral();
      await networks()[2].setValue(true);
      expect(preview()).toContain('Google (Loja Centro)');
      const names = page
        .byTest('post-preview')
        .findAll('button')
        .map(tab => tab.text());
      expect(names).toEqual([
        'Facebook (Loja Azul)',
        'Facebook',
        'Google (Loja Centro)',
      ]);
    });

    it('goes to the page of Google when it is only for it', async () => {
      await openGeneral();
      await networks()[0].setValue(false);
      await networks()[2].setValue(true);
      await caption().setValue('Novidade');
      await publish();
      expect(SocialPublicationsAPI.create.mock.lastCall[0]).toMatchObject({
        send: 'now',
        inbox_ids: [],
        google_profile_ids: [6],
      });
      expect(place()).toMatchObject({
        name: 'google_business_posts',
        query: { profile: '6' },
      });
    });
  });

  describe('in the page of Google', () => {
    it('has only the profiles, and starts with the one that was open', async () => {
      await openGoogle({ profile: 6 });
      expect(page.allByTest('network')).toHaveLength(2);
      expect(chosen()).toEqual([false, true]);
      page.wrapper.unmount();
      connect([CENTER]);
      await openGoogle();
      expect(chosen()).toEqual([true]);
    });

    it('makes an event', async () => {
      await openGoogle({ profile: 5 });
      expect(page.byTest('google-title').exists()).toBe(false);
      await topic(1);
      expect(page.byTest('google-coupon').exists()).toBe(false);
      await field('google-title').setValue('Inauguração');
      await field('google-starts-at').setValue('2027-01-02T09:00');
      await field('google-ends-at').setValue('2027-01-02T18:00');
      await action().setValue('book');
      await field('google-action-url').setValue('https://loja.example/lugar');
      expect(preview()).toContain('Inauguração');
      expect(preview()).toMatch(/De 2 de jan.* 09:00 até 2 de jan.* 18:00/);
      expect(preview()).toContain('Reservar');
      expect(await saveDraft()).toMatchObject({
        inbox_ids: [],
        google_profile_ids: [5],
        google_post: {
          ...EVENT,
          action: 'book',
          action_url: 'https://loja.example/lugar',
        },
      });
      expect(place()).toMatchObject({
        name: 'google_business_posts',
        query: { view: 'draft', profile: '5' },
      });
    });

    it('goes back to the profile that was open, or to one it went to', async () => {
      await openGoogle({ profile: 6 });
      await networks()[0].setValue(true);
      await caption().setValue('Novidade');
      await publish();
      expect(place().query).toEqual({ profile: '6' });
      page.wrapper.unmount();

      await openGoogle({ profile: 6 });
      await networks()[0].setValue(true);
      await networks()[1].setValue(false);
      expect(page.wrapper.find('a[href*="profile=6"]').exists()).toBe(true);
      await caption().setValue('Novidade');
      await publish();
      expect(place().query).toEqual({ profile: '5' });
    });

    it('makes an offer, that has no button', async () => {
      await openGoogle({ profile: 5 });
      await topic(2);
      expect(action().exists()).toBe(false);
      await field('google-title').setValue('10% na semana');
      await field('google-coupon').setValue('VERAO10');
      await page.wrapper.find('#google-terms').setValue('Um por pessoa');
      expect(preview()).toContain('Cupom: VERAO10');
      expect(preview()).toContain('Regras: Um por pessoa');
      expect((await saveDraft()).google_post).toMatchObject({
        topic: 'offer',
        coupon: 'VERAO10',
        terms: 'Um por pessoa',
      });
    });

    it('opens and changes one that is not out', async () => {
      await edit(publication());
      expect(chosen()).toEqual([true, false]);
      expect(field('google-title').element.value).toBe('Inauguração');
      await field('google-title').setValue('Grande inauguração');
      await page.byTest('save-draft').trigger('click');
      await flushPromises();
      expect(SocialPublicationsAPI.update).toHaveBeenCalledWith(
        '9',
        expect.objectContaining({
          google_profile_ids: [5],
          file_ids: [1],
          google_post: expect.objectContaining({
            title: 'Grande inauguração',
            starts_at: '2027-01-02T09:00',
          }),
        })
      );
    });

    it('leads to the connection when the login fell, and leaves the profile out', async () => {
      connect([profile(5, 'Loja Centro', false)]);
      await openGoogle();
      expect(chosen()).toEqual([false]);
      expect(page.byTest('connection-notice').text()).toContain(
        'O login do Google de Loja Centro precisa ser conectado de novo.'
      );
      await page.byTest('open-google-settings').trigger('click');
      await flushPromises();
      expect(place().name).toBe('google_business_settings');
    });

    it('says what to do without a profile', async () => {
      connect([]);
      await openGoogle();
      expect(page.byTest('google-posts-no-profile').exists()).toBe(true);
      expect(caption().exists()).toBe(false);
    });
  });
});
