import { DOMWrapper, flushPromises } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import instagramClient from 'dashboard/api/channel/instagramClient';
import SocialCollectionsAPI from 'dashboard/api/socialCollections';
import SocialConnectionsAPI from 'dashboard/api/socialConnections';
import SocialFilesAPI from 'dashboard/api/socialFiles';
import SocialPublicationsAPI from 'dashboard/api/socialPublications';
import { usePolicy } from 'dashboard/composables/usePolicy';
import ComposePage from '../ComposePage.vue';
import { mountSocialPage, useDialogs } from './support';

withFullI18n('pt_BR');
useDialogs();
vi.mock('dashboard/composables/usePolicy');
const alert = vi.hoisted(() => vi.fn());
vi.mock('dashboard/composables', async importOriginal => ({
  ...(await importOriginal()),
  useAlert: alert,
}));

const INSTAGRAM = {
  id: 3,
  name: 'Loja',
  username: 'loja',
  account: '@loja',
  label: 'Loja (@loja)',
  network: 'instagram',
  can_publish: true,
};
const FACEBOOK = {
  id: 5,
  name: 'Facebook',
  username: null,
  account: 'Loja Azul',
  label: 'Facebook (Loja Azul)',
  network: 'facebook',
  can_publish: null,
};
const file = (id, attributes = {}) => ({
  id,
  name: `foto-${id}.jpg`,
  kind: 'image',
  byte_size: 1000,
  width: 1080,
  height: 1350,
  duration_ms: null,
  url: `/files/${id}`,
  thumbnail_url: `/files/${id}/thumb`,
  collection_ids: [],
  ...attributes,
});
const publication = (attributes = {}) => ({
  id: 9,
  caption: 'Promoção',
  link: null,
  image_format: 'square',
  status: 'scheduled',
  scheduled_at: Date.UTC(2026, 11, 30, 21, 30) / 1000,
  editable: true,
  files: [file(1), file(2)],
  targets: [{ id: 70, inbox_id: 3, status: 'waiting' }],
  ...attributes,
});

let page;
const connect = (...connections) =>
  SocialConnectionsAPI.get.mockResolvedValue({
    data: { payload: connections, meta: { timezone: 'America/Sao_Paulo' } },
  });
const open = async (edited, { isAdmin = true } = {}) => {
  usePolicy.mockReturnValue({ checkPermissions: () => isAdmin });
  if (edited)
    SocialPublicationsAPI.show.mockResolvedValue({ data: { payload: edited } });
  page = edited
    ? await mountSocialPage(
        ComposePage,
        'social_posts_edit',
        {},
        { publicationId: edited.id }
      )
    : await mountSocialPage(ComposePage, 'social_posts_new');
};
const caption = () => page.wrapper.find('#social-caption');
const link = () => page.wrapper.find('input[type="url"]');
const networks = () => page.wrapper.findAll('input[type="checkbox"]');
const preview = () => page.byTest('post-preview');
const submit = async () => {
  await page.wrapper.find('form').trigger('submit');
  await flushPromises();
};
const dialog = () => new DOMWrapper(document.body).find('dialog[open]');
const confirm = async () => {
  await dialog().find('form').trigger('submit');
  await flushPromises();
};
const click = async name => {
  await page.byTest(name).trigger('click');
  await flushPromises();
};
const place = () => page.router.currentRoute.value;

describe('ComposePage', () => {
  beforeEach(() => {
    vi.useFakeTimers({ toFake: ['Date'], now: Date.UTC(2026, 11, 28, 15, 10) });
    alert.mockReset();
    ['create', 'update', 'show'].forEach(name =>
      vi
        .spyOn(SocialPublicationsAPI, name)
        .mockReset()
        .mockResolvedValue({ data: { payload: publication() } })
    );
    vi.spyOn(SocialConnectionsAPI, 'get').mockReset();
    vi.spyOn(SocialFilesAPI, 'upload').mockReset();
    vi.spyOn(SocialFilesAPI, 'get')
      .mockReset()
      .mockResolvedValue({
        data: {
          payload: [file(1), file(2), file(3)],
          meta: {
            total: 3,
            per_page: 24,
            limits: { image: 5000, video: 5000 },
          },
        },
      });
    vi.spyOn(SocialCollectionsAPI, 'get')
      .mockReset()
      .mockResolvedValue({ data: { payload: [] } });
    connect(INSTAGRAM, FACEBOOK);
  });
  afterEach(() => {
    page.wrapper.unmount();
    vi.useRealTimers();
  });

  it('publishes on both networks, only after a confirmation', async () => {
    await open();
    expect(networks().map(({ element }) => element.checked)).toEqual([
      true,
      true,
    ]);
    await caption().setValue('Chegou o verão');
    await submit();
    expect(SocialPublicationsAPI.create).not.toHaveBeenCalled();
    expect(dialog().text()).toContain(
      'Vai sair em: Loja (@loja), Facebook (Loja Azul).'
    );
    await confirm();
    expect(SocialPublicationsAPI.create).toHaveBeenCalledWith({
      request_id: expect.stringMatching(/^[0-9a-f-]{36}$/),
      inbox_ids: [3, 5],
      google_profile_ids: [],
      google_post: {},
      file_ids: [],
      caption: 'Chegou o verão',
      link: '',
      image_format: 'original',
      send: 'now',
      scheduled_at: undefined,
    });
    expect(place()).toMatchObject({ name: 'social_posts', query: {} });
  });

  it('schedules in the time of the account', async () => {
    await open();
    await caption().setValue('Amanhã tem');
    await page.wrapper.findAll('input[type="radio"]')[1].setValue();
    const field = page.wrapper.find('input[type="datetime-local"]');
    // 12:10 in São Paulo: the next full hour with time to spare.
    expect(field.element.value).toBe('2026-12-28T13:00');
    expect(page.wrapper.text()).toMatch(/Horário .*de Brasília/);
    await field.setValue('2026-12-29T09:30');
    await submit();
    expect(SocialPublicationsAPI.create.mock.lastCall[0]).toMatchObject({
      send: 'schedule',
      scheduled_at: '2026-12-29T09:30',
    });
    expect(place()).toMatchObject({
      name: 'social_posts',
      query: { view: 'scheduled' },
    });
  });

  it('keeps what was written when it is refused, and sends it as the same post', async () => {
    SocialPublicationsAPI.create.mockRejectedValueOnce({
      response: { data: { error: 'O Instagram precisa de uma foto.' } },
    });
    await open();
    await caption().setValue('Sem foto');
    await submit();
    await confirm();
    expect(page.wrapper.find('[role="alert"]').text()).toBe(
      'O Instagram precisa de uma foto.'
    );
    expect(dialog().exists()).toBe(false);
    expect(caption().element.value).toBe('Sem foto');
    await click('save-draft');
    const [[first], [second]] = SocialPublicationsAPI.create.mock.calls;
    expect(second.request_id).toBe(first.request_id);
    expect(second.send).toBe('draft');
    expect(place().query).toEqual({ view: 'draft' });
    expect(alert).toHaveBeenLastCalledWith('Rascunho salvo.');
  });

  it('says so when an earlier try, whose answer was lost, is already going out', async () => {
    SocialPublicationsAPI.create
      .mockRejectedValueOnce(new Error())
      .mockResolvedValueOnce({
        data: {
          payload: publication({ status: 'publishing', editable: false }),
        },
      });
    await open();
    await submit();
    await confirm();
    await caption().setValue('Mudei de ideia');
    await click('save-draft');
    expect(alert).toHaveBeenLastCalledWith(
      'Esta publicação já foi enviada e não pode mais ser editada.'
    );
    expect(place().query).toEqual({ view: 'scheduled' });
  });

  it.each([
    ['another text', 'Texto novo', 200, true],
    ['the same text', 'Texto', 200, false],
    ['another text, when only this one arrived', 'Texto novo', 201, false],
  ])(
    'publishes again after a lost answer, with %s',
    async (_, text, status, isTooLate) => {
      const kept = publication({
        status: 'publishing',
        editable: false,
        caption: status === 201 ? text : 'Texto',
        image_format: 'original',
        files: [],
        targets: [{ inbox_id: 3 }, { inbox_id: 5 }],
      });
      SocialPublicationsAPI.create
        .mockRejectedValueOnce(new Error())
        .mockResolvedValueOnce({ status, data: { payload: kept } });
      await open();
      await caption().setValue('Texto');
      await submit();
      await confirm();
      await caption().setValue(text);
      await submit();
      await confirm();
      expect(alert).toHaveBeenLastCalledWith(
        isTooLate
          ? 'Esta publicação já foi enviada e não pode mais ser editada.'
          : 'Publicando. Isso pode levar alguns minutos.'
      );
      expect(place().query).toEqual(isTooLate ? { view: 'scheduled' } : {});
    }
  );

  it('takes a link only for Facebook alone and without files', async () => {
    await open();
    expect(link().element.disabled).toBe(true);
    await networks()[0].setValue(false);
    expect(link().element.disabled).toBe(false);
    await link().setValue('https://loja.example/verao');
    expect(preview().text()).toContain('https://loja.example/verao');
    await networks()[0].setValue(true);
    expect(preview().text()).not.toContain('https://loja.example/verao');
    await click('save-draft');
    expect(SocialPublicationsAPI.create.mock.lastCall[0].link).toBe('');
  });

  it('counts the caption with the limit of the chosen networks', async () => {
    await open();
    await caption().setValue('a'.repeat(2201));
    expect(page.wrapper.text()).toContain('2.201 de 2.200 caracteres');
    await networks()[0].setValue(false);
    expect(page.wrapper.text()).toContain('2.201 de 63.206 caracteres');
  });

  describe('a network that has not allowed posts', () => {
    beforeEach(() => {
      connect({ ...INSTAGRAM, can_publish: false }, FACEBOOK);
    });

    it('is left out and can be reconnected by an administrator', async () => {
      const authorize = vi
        .spyOn(instagramClient, 'generateAuthorization')
        .mockRejectedValue(new Error());
      await open();
      expect(networks()[0].element).toMatchObject({
        checked: false,
        disabled: true,
      });
      expect(page.byTest('connection-notice').text()).toContain(
        'O Loja ainda não deu permissão para publicar.'
      );
      await click('reconnect');
      expect(authorize).toHaveBeenCalledWith({ inbox_id: 3 });
      expect(alert).toHaveBeenCalled();
    });

    it('tells the others to ask an administrator', async () => {
      await open(null, { isAdmin: false });
      expect(page.byTest('connection-notice').text()).toContain(
        'Peça a um administrador'
      );
      expect(page.byTest('reconnect').exists()).toBe(false);
    });

    it('keeps a post for it as a draft only', async () => {
      await open(publication());
      expect(page.byTest('send').element.disabled).toBe(true);
      expect(page.byTest('save-draft').element.disabled).toBe(false);
      await networks()[0].setValue(false);
      await networks()[1].setValue(true);
      expect(page.byTest('send').element.disabled).toBe(false);
    });
  });

  it('changes one that is scheduled', async () => {
    await open(publication());
    expect(
      page.wrapper.find('input[type="datetime-local"]').element.value
    ).toBe('2026-12-30T18:30');
    await caption().setValue('Promoção nova');
    await submit();
    expect(SocialPublicationsAPI.update).toHaveBeenCalledWith('9', {
      inbox_ids: [3],
      google_profile_ids: [],
      google_post: {},
      file_ids: [1, 2],
      caption: 'Promoção nova',
      link: '',
      image_format: 'square',
      send: 'schedule',
      scheduled_at: '2026-12-30T18:30',
    });
  });

  it('goes back when the post is already on its way', async () => {
    await open(publication({ status: 'publishing', editable: false }));
    expect(place().name).toBe('social_posts');
    expect(alert).toHaveBeenCalledWith(
      'Esta publicação já foi enviada e não pode mais ser editada.'
    );
  });

  it('says that it did not open and tries again', async () => {
    SocialConnectionsAPI.get.mockRejectedValueOnce(new Error());
    await open();
    expect(page.wrapper.text()).toContain(
      'Não foi possível abrir a publicação.'
    );
    await page.wrapper
      .findAll('button')
      .find(button => button.text().includes('Tentar'))
      .trigger('click');
    await flushPromises();
    expect(caption().exists()).toBe(true);
  });

  describe('files', () => {
    const chosen = () =>
      page
        .allByTest('chosen-file')
        .map(item => item.find('img').attributes('src'));

    it('come from the library in the order of the clicks, and can be moved', async () => {
      await open();
      await click('from-library');
      const tiles = dialog().findAll('[data-testid="social-file"]');
      await tiles[2].trigger('click');
      await tiles[0].trigger('click');
      await tiles[1].trigger('click');
      await tiles[1].trigger('click');
      expect(dialog().text()).toContain('Usar (2)');
      await dialog().find('form').trigger('submit');
      expect(chosen()).toEqual(['/files/3/thumb', '/files/1/thumb']);
      await page.allByTest('move-earlier')[1].trigger('click');
      expect(chosen()).toEqual(['/files/1/thumb', '/files/3/thumb']);
      await page.allByTest('remove-file')[0].trigger('click');
      await click('save-draft');
      expect(SocialPublicationsAPI.create.mock.lastCall[0].file_ids).toEqual([
        3,
      ]);
    });

    it('come from the device, and the post waits for them', async () => {
      let finish;
      SocialFilesAPI.upload.mockReturnValue(
        new Promise(resolve => {
          finish = resolve;
        })
      );
      await open();
      const picker = page.byTest('file-picker');
      Object.defineProperty(picker.element, 'files', {
        value: [new File(['x'], 'nova.jpg', { type: 'image/jpeg' })],
      });
      await picker.trigger('change');
      await flushPromises();
      expect(page.byTest('send').element.disabled).toBe(true);
      expect(page.byTest('save-draft').element.disabled).toBe(true);
      finish({ data: { payload: file(8) } });
      await flushPromises();
      expect(chosen()).toEqual(['/files/8/thumb']);
      expect(page.byTest('send').element.disabled).toBe(false);
    });

    it('are shown in the preview one by one, in the chosen format', async () => {
      await open(publication());
      const picture = () => preview().find('img');
      expect(picture().attributes('src')).toBe('/files/1');
      expect(preview().text()).toContain('1/2');
      expect(preview().find('[style*="aspect-ratio: 1"]').exists()).toBe(true);
      await click('preview-next');
      expect(picture().attributes('src')).toBe('/files/2');
      expect(page.byTest('preview-next').exists()).toBe(false);
      await page.allByTest('remove-file')[1].trigger('click');
      expect(picture().attributes('src')).toBe('/files/1');
    });
  });

  describe('leaving', () => {
    const leave = () => {
      const going = page.router.push({
        name: 'social_library',
        params: { accountId: 1 },
      });
      return flushPromises().then(() => going);
    };

    it('asks before losing what was written', async () => {
      await open();
      await caption().setValue('Quase pronta');
      const staying = page.router.push({ name: 'social_library' });
      await flushPromises();
      expect(dialog().text()).toContain('Sair sem salvar?');
      await dialog().findAll('button')[0].trigger('click');
      await staying;
      expect(place().name).toBe('social_posts_new');

      const going = page.router.push({ name: 'social_library' });
      await flushPromises();
      await confirm();
      await going;
      expect(place().name).toBe('social_library');
    });

    it('does not ask when nothing was changed', async () => {
      await open(publication());
      await leave();
      expect(place().name).toBe('social_library');
    });
  });
});
