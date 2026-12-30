import { flushPromises } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import SocialCollectionsAPI from 'dashboard/api/socialCollections';
import SocialFilesAPI from 'dashboard/api/socialFiles';
import LibraryPage from '../LibraryPage.vue';
import { measureVideo } from '../media';
import { mountSocialPage, useDialogs } from './support';

withFullI18n('pt_BR');
useDialogs();
// The tabs have their own spec.
vi.mock('dashboard/components-next/screenTabs/ScreenTabs.vue', () => ({
  default: { props: ['group'], template: '<nav />' },
}));
vi.mock('../media', async importOriginal => ({
  ...(await importOriginal()),
  measureVideo: vi.fn(),
}));
const alert = vi.hoisted(() => vi.fn());
vi.mock('dashboard/composables', async importOriginal => ({
  ...(await importOriginal()),
  useAlert: alert,
}));

const MB = 1024 * 1024;
const file = (id, attributes = {}) => ({
  id,
  name: `foto-${id}.jpg`,
  kind: 'image',
  byte_size: 2 * MB,
  width: 1080,
  height: 1350,
  duration_ms: null,
  created_at: 1766000000,
  created_by: 'Ana Teste',
  collection_ids: [],
  url: `/files/${id}`,
  download_url: `/files/${id}?disposition=attachment`,
  thumbnail_url: `/files/${id}/thumb`,
  ...attributes,
});
const answer = (payload, total = payload.length) =>
  SocialFilesAPI.get.mockResolvedValue({
    data: {
      payload,
      meta: { total, per_page: 24, limits: { image: 5 * MB, video: 10 * MB } },
    },
  });
const sent = (name, type, size = 1000) => {
  const chosen = new File(['x'], name, { type });
  Object.defineProperty(chosen, 'size', { value: size });
  return chosen;
};

let page;
const open = async () => {
  page = await mountSocialPage(LibraryPage, 'social_library');
  return page;
};
const choose = async files => {
  const picker = page.byTest('file-picker');
  Object.defineProperty(picker.element, 'files', {
    value: files,
    configurable: true,
  });
  await picker.trigger('change');
  await flushPromises();
};
const button = text =>
  page.wrapper.findAll('button').find(item => item.text().trim() === text);
const dialog = () => page.wrapper.findAll('dialog[open]').at(-1);
const confirm = async () => {
  await dialog().find('form').trigger('submit');
  await flushPromises();
};

describe('LibraryPage', () => {
  beforeEach(() => {
    alert.mockReset();
    measureVideo.mockReset().mockResolvedValue({});
    ['get', 'upload', 'update', 'delete', 'uses'].forEach(name =>
      vi.spyOn(SocialFilesAPI, name).mockReset().mockResolvedValue({})
    );
    ['get', 'create', 'update', 'delete'].forEach(name =>
      vi.spyOn(SocialCollectionsAPI, name).mockReset().mockResolvedValue({})
    );
    SocialFilesAPI.upload.mockResolvedValue({ data: { payload: file(8) } });
    SocialCollectionsAPI.get.mockResolvedValue({
      data: { payload: [{ id: 7, name: 'Verão', files_count: 1 }] },
    });
    answer([
      file(1),
      file(2, { name: 'vitrine.mp4', kind: 'video', duration_ms: 75000 }),
    ]);
  });
  afterEach(() => page.wrapper.unmount());

  it('shows the files, with the duration of a video, and the limits', async () => {
    await open();
    const tiles = page.allByTest('social-file');
    expect(tiles.map(tile => tile.text())).toEqual([
      'foto-1.jpg',
      '1:15 vitrine.mp4'.replace(' ', ''),
    ]);
    expect(tiles[0].find('img').attributes('src')).toBe('/files/1/thumb');
    expect(tiles[1].find('video').attributes('src')).toBe('/files/2#t=0.1');
    expect(page.wrapper.text()).toContain('de até 5 MB');
  });

  it('searches and filters from the first page', async () => {
    await open();
    await page.wrapper.find('input[type="search"]').setValue(' vitrine ');
    await vi.waitFor(() =>
      expect(SocialFilesAPI.get.mock.lastCall[0].q).toBe('vitrine')
    );
    await page.wrapper.find('select').setValue('video');
    await button('Verão 1').trigger('click');
    await flushPromises();
    expect(SocialFilesAPI.get.mock.lastCall[0]).toMatchObject({
      q: 'vitrine',
      kind: 'video',
      collection_id: '7',
      page: 1,
    });
  });

  it('sends the chosen files one by one to the open collection', async () => {
    measureVideo.mockResolvedValue({ width: 1080, height: 1920 });
    await open();
    await button('Verão 1').trigger('click');
    await flushPromises();
    let finish;
    SocialFilesAPI.upload.mockImplementationOnce(({ onUploadProgress }) => {
      onUploadProgress({ loaded: 40, total: 100 });
      return new Promise(resolve => {
        finish = resolve;
      });
    });
    const photo = sent('nova.png', 'image/png');
    const video = sent('novo.mp4', 'video/mp4');
    await choose([photo, video]);
    expect(SocialFilesAPI.upload).toHaveBeenCalledTimes(1);
    expect(page.byTest('uploads').text()).toMatch(/nova.png\s*40%/);
    expect(page.byTest('uploads').text()).toMatch(/novo.mp4\s*Na fila/);

    SocialFilesAPI.get.mockClear();
    finish({ data: { payload: file(8) } });
    await flushPromises();
    expect(
      SocialFilesAPI.upload.mock.calls.map(([call]) => call)
    ).toMatchObject([
      { file: photo, collectionIds: [7], measures: {} },
      {
        file: video,
        collectionIds: [7],
        measures: { width: 1080, height: 1920 },
      },
    ]);
    expect(page.byTest('uploads').exists()).toBe(false);
    expect(alert).toHaveBeenCalledWith('2 arquivos enviados.');
    expect(SocialFilesAPI.get).toHaveBeenCalledTimes(1);
  });

  it('refuses the wrong type and size before sending, and shows what the server said', async () => {
    SocialFilesAPI.upload.mockRejectedValue({
      response: { data: { error: 'Não deu para abrir esta foto.' } },
    });
    await open();
    await choose([
      sent('nota.pdf', 'application/pdf'),
      sent('grande.jpg', 'image/jpeg', 6 * MB),
      sent('ruim.jpg', 'image/jpeg'),
    ]);
    expect(SocialFilesAPI.upload).toHaveBeenCalledTimes(1);
    const text = page.byTest('uploads').text();
    expect(text).toContain('Este tipo de arquivo não é aceito.');
    expect(text).toContain('Este arquivo passou do limite de 5 MB.');
    expect(text).toContain('Não deu para abrir esta foto.');
    expect(alert).not.toHaveBeenCalled();
    await page.byTest('uploads').find('button').trigger('click');
    expect(page.byTest('uploads').text()).not.toContain('nota.pdf');
  });

  it('renames a file and puts it in a collection', async () => {
    await open();
    await page.allByTest('social-file')[0].trigger('click');
    expect(dialog().text()).toContain('1080 × 1350 pixels');
    expect(dialog().text()).toContain('por Ana Teste');
    await dialog().find('input:not([type="checkbox"])').setValue(' capa.jpg ');
    await dialog().find('input[type="checkbox"]').setValue(true);
    await confirm();
    expect(SocialFilesAPI.update).toHaveBeenCalledWith(1, {
      name: 'capa.jpg',
      collection_ids: [7],
    });
    expect(dialog()).toBeUndefined();
  });

  it('shows where a file was used', async () => {
    SocialFilesAPI.uses.mockResolvedValueOnce({
      data: {
        payload: [
          {
            id: 4,
            caption: 'Promoção de verão',
            status: 'scheduled',
            scheduled_at: 1798700400,
            published_at: null,
            networks: ['instagram', 'facebook'],
          },
        ],
      },
    });
    await open();
    await page.allByTest('social-file')[0].trigger('click');
    await flushPromises();
    expect(SocialFilesAPI.uses).toHaveBeenCalledWith(1);
    expect(page.byTest('file-uses').text()).toMatch(
      /Promoção de verão.*Agendada.*Instagram.*Facebook/
    );

    SocialFilesAPI.uses.mockResolvedValueOnce({ data: { payload: [] } });
    await page.allByTest('social-file')[1].trigger('click');
    await flushPromises();
    expect(page.byTest('file-uses').text()).toContain('Ainda não foi usado');
  });

  it('deletes a file only after the confirmation, and keeps it open on failure', async () => {
    SocialFilesAPI.delete.mockRejectedValueOnce(new Error());
    await open();
    await page.allByTest('social-file')[0].trigger('click');
    await page.byTest('delete-file').trigger('click');
    expect(dialog().text()).toContain('foto-1.jpg sai da biblioteca de vez.');
    expect(SocialFilesAPI.delete).not.toHaveBeenCalled();
    await confirm();
    expect(alert).toHaveBeenLastCalledWith(
      'Não foi possível excluir o arquivo. Tente de novo.'
    );
    await confirm();
    expect(SocialFilesAPI.delete).toHaveBeenLastCalledWith(1);
    expect(dialog()).toBeUndefined();
  });

  it('creates, renames and deletes a collection', async () => {
    SocialCollectionsAPI.create.mockResolvedValue({
      data: { payload: { id: 8, name: 'Natal' } },
    });
    await open();
    await page.byTest('new-collection').trigger('click');
    await dialog().find('input').setValue('Natal');
    SocialCollectionsAPI.get.mockResolvedValue({
      data: { payload: [{ id: 8, name: 'Natal', files_count: 0 }] },
    });
    answer([]);
    await confirm();
    expect(SocialCollectionsAPI.create).toHaveBeenCalledWith({ name: 'Natal' });
    expect(SocialFilesAPI.get.mock.lastCall[0]).toMatchObject({
      collection_id: '8',
    });
    expect(page.wrapper.text()).toContain(
      'Esta coleção ainda não tem arquivos.'
    );

    const pick = async text => {
      await page.wrapper
        .find('[aria-label="Opções da coleção Natal"]')
        .trigger('click');
      await flushPromises();
      [...document.querySelectorAll('[role="menuitem"]')]
        .find(item => item.textContent.includes(text))
        .click();
      await flushPromises();
    };
    await pick('Renomear');
    expect(dialog().find('input').element.value).toBe('Natal');
    await dialog().find('input').setValue('Natal 2026');
    await confirm();
    expect(SocialCollectionsAPI.update).toHaveBeenCalledWith(8, {
      name: 'Natal 2026',
    });

    await pick('Excluir');
    expect(dialog().text()).toContain('Os arquivos continuam na biblioteca.');
    await confirm();
    expect(SocialCollectionsAPI.delete).toHaveBeenCalledWith(8);
    expect(SocialFilesAPI.get.mock.lastCall[0].collection_id).toBeUndefined();
  });

  it('says why a collection was refused', async () => {
    SocialCollectionsAPI.create.mockRejectedValue(
      Object.assign(new Error(), {
        response: { data: { message: 'Nome da coleção já está em uso' } },
      })
    );
    await open();
    await page.byTest('new-collection').trigger('click');
    expect(dialog().find('input').attributes('maxlength')).toBe('80');
    await dialog().find('input').setValue('Natal');
    await confirm();
    expect(alert).toHaveBeenLastCalledWith('Nome da coleção já está em uso');
  });

  it('invites to send the first file, and says when the library does not load', async () => {
    answer([]);
    await open();
    expect(page.wrapper.text()).toContain('Sua biblioteca está vazia');
    page.wrapper.unmount();

    SocialFilesAPI.get.mockRejectedValue(new Error());
    await open();
    expect(page.wrapper.text()).toContain(
      'Não foi possível carregar a biblioteca.'
    );
  });
});
