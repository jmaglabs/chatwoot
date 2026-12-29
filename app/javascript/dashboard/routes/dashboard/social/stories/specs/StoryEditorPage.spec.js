import { flushPromises } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import SocialCollectionsAPI from 'dashboard/api/socialCollections';
import SocialConnectionsAPI from 'dashboard/api/socialConnections';
import SocialFilesAPI from 'dashboard/api/socialFiles';
import SocialPublicationsAPI from 'dashboard/api/socialPublications';
import { usePolicy } from 'dashboard/composables/usePolicy';
import StoryEditorPage from '../StoryEditorPage.vue';
import { mountSocialPage, useDialogs } from '../../specs/support';

withFullI18n('pt_BR');
useDialogs();
vi.mock('dashboard/composables/usePolicy');
const alert = vi.hoisted(() => vi.fn());
vi.mock('dashboard/composables', async importOriginal => ({
  ...(await importOriginal()),
  useAlert: alert,
}));
vi.mock('dashboard/helper/DOMHelpers', async importOriginal => ({
  ...(await importOriginal()),
  loadScript: () => Promise.resolve(),
}));

const connection = (id, network, attributes = {}) => ({
  id,
  name: network === 'facebook' ? 'Facebook' : 'Loja',
  username: network === 'facebook' ? null : 'loja',
  account: network === 'facebook' ? 'Loja Azul' : '@loja',
  label: network === 'facebook' ? 'Facebook (Loja Azul)' : 'Loja (@loja)',
  network,
  can_publish: true,
  ...attributes,
});
const file = (id, attributes = {}) => ({
  id,
  name: `foto-${id}.jpg`,
  kind: 'image',
  url: `https://files/${id}`,
  thumbnail_url: `https://files/${id}t`,
  collection_ids: [],
  ...attributes,
});
const saved = attributes => ({
  data: {
    payload: {
      id: 7,
      kind: 'story',
      status: 'scheduled',
      editable: true,
      scheduled_at: Date.UTC(2026, 11, 30, 12) / 1000,
      image_format: 'fill',
      mentions: ['ana'],
      files: [file(1)],
      targets: [{ id: 1, inbox_id: 3 }],
      ...attributes,
    },
  },
});

let page;
const open = async (
  { connections, id } = {
    connections: [connection(3, 'instagram'), connection(5, 'facebook')],
  }
) => {
  SocialConnectionsAPI.get.mockResolvedValue({
    data: {
      payload: connections || [connection(3, 'instagram')],
      meta: { timezone: 'America/Sao_Paulo' },
    },
  });
  page = await mountSocialPage(
    StoryEditorPage,
    id ? 'social_stories_edit' : 'social_stories_new',
    {},
    id ? { publicationId: id } : {}
  );
  return page;
};
const press = async test => {
  await page.byTest(test).trigger('click');
  await flushPromises();
};
const chooseFile = async index => {
  await press('from-library');
  await page.allByTest('social-file')[index].trigger('click');
  await page.wrapper
    .findAll('dialog[open] button')
    .find(button => button.text().startsWith('Usar'))
    .trigger('click');
};

describe('StoryEditorPage', () => {
  beforeEach(() => {
    vi.useFakeTimers({
      toFake: ['Date'],
      now: Date.UTC(2026, 11, 28, 15, 10),
    });
    usePolicy.mockReturnValue({ checkPermissions: () => true });
    vi.spyOn(SocialConnectionsAPI, 'get').mockReset();
    vi.spyOn(SocialCollectionsAPI, 'get').mockResolvedValue({
      data: { payload: [] },
    });
    vi.spyOn(SocialFilesAPI, 'get').mockResolvedValue({
      data: {
        payload: [file(1), file(2), file(3, { kind: 'video' })],
        meta: {
          total: 3,
          per_page: 24,
          limits: { image: 8e6, video: 1e8 },
        },
      },
    });
    vi.spyOn(SocialPublicationsAPI, 'show').mockReset();
    vi.spyOn(SocialPublicationsAPI, 'create')
      .mockReset()
      .mockResolvedValue(saved());
    vi.spyOn(SocialPublicationsAPI, 'update')
      .mockReset()
      .mockResolvedValue(saved());
  });
  afterEach(() => {
    page.wrapper.unmount();
    vi.useRealTimers();
  });

  it('publishes only after a file is chosen and the person confirms', async () => {
    await open();
    expect(page.byTest('send').attributes()).toHaveProperty('disabled');
    await chooseFile(0);
    // Another one takes its place.
    await chooseFile(1);
    expect(page.allByTest('chosen-file')).toHaveLength(1);
    await page.wrapper
      .find('[data-testid="mentions"] input')
      .setValue('@ana, bia');

    await page.wrapper.find('form').trigger('submit');
    expect(SocialPublicationsAPI.create).not.toHaveBeenCalled();
    expect(page.wrapper.find('dialog[open]').text()).toContain(
      'Vai sair em: Loja (@loja), Facebook (Loja Azul).'
    );
    await page.wrapper
      .findAll('dialog[open] button')
      .find(button => button.text() === 'Publicar')
      .trigger('click');
    await flushPromises();
    expect(SocialPublicationsAPI.create).toHaveBeenCalledTimes(1);
    expect(SocialPublicationsAPI.create.mock.lastCall[0]).toMatchObject({
      kind: 'story',
      inbox_ids: [3, 5],
      file_ids: [2],
      image_format: 'whole',
      mentions: ['ana', 'bia'],
      send: 'now',
      request_id: expect.any(String),
    });
    expect(page.router.currentRoute.value).toMatchObject({
      name: 'social_stories',
      query: { view: 'scheduled' },
    });
  });

  it('schedules on the clock of the account', async () => {
    await open();
    await chooseFile(0);
    await page.wrapper.findAll('input[type="radio"]').at(-1).setValue(true);
    // 12:10 in São Paulo: the next full hour that is not too close.
    expect(page.byTest('scheduled-at').find('input').element.value).toBe(
      '2026-12-28T13:00'
    );
    await page
      .byTest('scheduled-at')
      .find('input')
      .setValue('2026-12-31T20:00');
    await page.wrapper.find('form').trigger('submit');
    await flushPromises();
    expect(SocialPublicationsAPI.create.mock.lastCall[0]).toMatchObject({
      send: 'schedule',
      scheduled_at: '2026-12-31T20:00',
    });
  });

  it('asks how the picture fits only for a photo, and for mentions only on Instagram', async () => {
    await open();
    await chooseFile(0);
    expect(page.wrapper.text()).toContain('Como a foto aparece');
    await chooseFile(2);
    expect(page.wrapper.text()).not.toContain('Como a foto aparece');
    await page
      .allByTest('network')[0]
      .find('input[type="checkbox"]')
      .trigger('change');
    expect(page.byTest('mentions').exists()).toBe(false);
  });

  it('does not send to a network that did not allow it', async () => {
    await open({
      connections: [
        connection(3, 'instagram', { can_publish: false }),
        connection(5, 'facebook'),
      ],
    });
    expect(page.byTest('connection-notice').text()).toContain('Loja');
    await chooseFile(0);
    await press('save-draft');
    expect(SocialPublicationsAPI.create.mock.lastCall[0]).toMatchObject({
      inbox_ids: [5],
      send: 'draft',
    });
  });

  it('takes to the one going out when the answer of an earlier try was lost', async () => {
    SocialPublicationsAPI.create.mockResolvedValue(
      saved({ status: 'publishing', editable: false })
    );
    await open();
    await chooseFile(0);
    await press('save-draft');
    expect(page.router.currentRoute.value.query).toEqual({ view: 'scheduled' });
  });

  it.each([
    ['another photo', 1, 'Este story já foi enviado'],
    ['the same photo', 0, 'Publicando'],
  ])('publishes again after a lost answer, with %s', async (_, index, text) => {
    const publish = async () => {
      await page.wrapper.find('form').trigger('submit');
      await page.wrapper
        .findAll('dialog[open] button')
        .find(button => button.text() === 'Publicar')
        .trigger('click');
      await flushPromises();
    };
    const kept = saved({
      status: 'publishing',
      editable: false,
      image_format: 'whole',
      mentions: [],
      targets: [{ inbox_id: 5 }, { inbox_id: 3 }],
    });
    SocialPublicationsAPI.create
      .mockRejectedValueOnce(new Error())
      .mockResolvedValueOnce({ status: 200, ...kept });
    await open();
    await chooseFile(0);
    await publish();
    if (index) await chooseFile(index);
    await publish();
    expect(SocialPublicationsAPI.create).toHaveBeenCalledTimes(2);
    expect(alert.mock.lastCall[0]).toContain(text);
  });

  it('opens one that is scheduled and keeps the change', async () => {
    SocialPublicationsAPI.show.mockResolvedValue(saved());
    await open({ id: 7 });
    expect(page.byTest('mentions').find('input').element.value).toBe('@ana');
    expect(page.byTest('scheduled-at').find('input').element.value).toBe(
      '2026-12-30T09:00'
    );
    await page.wrapper.find('form').trigger('submit');
    await flushPromises();
    expect(SocialPublicationsAPI.update).toHaveBeenCalledWith(
      '7',
      expect.objectContaining({ image_format: 'fill', send: 'schedule' })
    );
  });

  it('goes back when it was already sent', async () => {
    SocialPublicationsAPI.show.mockResolvedValue(
      saved({ status: 'published', editable: false })
    );
    await open({ id: 7 });
    expect(page.router.currentRoute.value.name).toBe('social_stories');
  });

  it('keeps what was typed and says why when it is refused', async () => {
    SocialPublicationsAPI.create.mockRejectedValue({
      response: { data: { error: 'O vídeo precisa ter de 3 a 60 segundos.' } },
    });
    await open();
    await chooseFile(2);
    await press('save-draft');
    expect(page.wrapper.find('[role="alert"]').text()).toBe(
      'O vídeo precisa ter de 3 a 60 segundos.'
    );
    expect(page.allByTest('chosen-file')).toHaveLength(1);
  });
});
