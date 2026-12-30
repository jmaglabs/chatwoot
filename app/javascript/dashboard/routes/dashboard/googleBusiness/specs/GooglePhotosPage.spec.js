import { flushPromises } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import GoogleBusinessAPI from 'dashboard/api/googleBusiness';
import SocialFilesAPI from 'dashboard/api/socialFiles';
import { refusal } from '../../settings/googleBusiness/specs/fixtures';
import MediaPicker from '../../social/components/MediaPicker.vue';
import { mountSocialPage, useDialogs } from '../../social/specs/support';
import GooglePhotosPage from '../GooglePhotosPage.vue';
import { useStores } from './profilePages';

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

const photo = (id, over = {}) => ({
  id,
  url: `https://fotos.example/${id}`,
  thumbnail_url: `https://fotos.example/${id}/p`,
  video: false,
  category: 'exterior',
  created_at: Date.UTC(2026, 11, 20, 15) / 1000,
  views: 1,
  ...over,
});
const listed = (payload, token = null, total = 3) => ({
  data: { payload, meta: { total, next_page_token: token } },
});

let page;
const open = async () => {
  page = await mountSocialPage(GooglePhotosPage, 'google_business_photos');
};
const photos = () => page.allByTest('google-photo');
const dialog = () => page.wrapper.find('dialog[open]');

describe('GooglePhotosPage', () => {
  beforeEach(() => {
    alert.mockReset();
    useStores();
    vi.spyOn(SocialFilesAPI, 'get').mockReset().mockRejectedValue(new Error());
    vi.spyOn(GoogleBusinessAPI, 'getPhotos')
      .mockReset()
      .mockResolvedValue(listed([photo('a'), photo('b')]));
    vi.spyOn(GoogleBusinessAPI, 'addPhoto').mockReset().mockResolvedValue({});
    vi.spyOn(GoogleBusinessAPI, 'deletePhoto')
      .mockReset()
      .mockResolvedValue({});
  });
  afterEach(() => page.wrapper.unmount());

  it('shows the photos of the business, page by page', async () => {
    GoogleBusinessAPI.getPhotos
      .mockResolvedValueOnce(
        listed(
          [
            photo('a', { views: 1500 }),
            photo('b', { category: null, created_at: null, views: null }),
          ],
          'next'
        )
      )
      .mockResolvedValueOnce(listed([photo('c', { video: true })]));
    await open();
    expect(page.wrapper.text()).toContain('3 fotos');
    const [first, other] = photos().map(item => item.text());
    expect(first).toMatch(/Fachada\s*20\/12\/2026 · 1\.500 visualizações/);
    expect(other).toBe('Sem categoria');

    await page.byTest('more-google-photos').trigger('click');
    await flushPromises();
    expect(GoogleBusinessAPI.getPhotos.mock.lastCall).toEqual([
      5,
      { pageToken: 'next', signal: expect.any(AbortSignal) },
    ]);
    expect(photos()).toHaveLength(3);
    expect(page.byTest('more-google-photos').exists()).toBe(false);
  });

  it('sends a photo with where it goes', async () => {
    await open();
    await page.byTest('add-google-photo').trigger('click');
    // The dialog of the library is inside this one here.
    const confirm = () => dialog().findAll('button[type="submit"]').at(-1);
    expect(confirm().attributes('disabled')).toBeDefined();

    page.wrapper
      .findComponent(MediaPicker)
      .vm.$emit('update:modelValue', [
        { id: 9, name: 'a.jpg', kind: 'image', url: '/a' },
      ]);
    await dialog().find('select').setValue('cover');
    expect(confirm().attributes('disabled')).toBeUndefined();
    expect(dialog().text()).toContain('O perfil tem só uma.');
    await dialog().find('form').trigger('submit');
    await flushPromises();
    expect(GoogleBusinessAPI.addPhoto).toHaveBeenCalledWith(5, {
      fileId: 9,
      category: 'cover',
    });
    expect(alert).toHaveBeenCalledWith(
      'Foto enviada. O Google pode levar um tempo para mostrar.'
    );
    expect(dialog().exists()).toBe(false);
    expect(GoogleBusinessAPI.getPhotos).toHaveBeenCalledTimes(2);
  });

  it('keeps the photo chosen when Google refuses it', async () => {
    GoogleBusinessAPI.addPhoto.mockRejectedValue(
      refusal('A foto é pequena demais.')
    );
    await open();
    await page.byTest('add-google-photo').trigger('click');
    page.wrapper
      .findComponent(MediaPicker)
      .vm.$emit('update:modelValue', [
        { id: 9, name: 'a.jpg', kind: 'image', url: '/a' },
      ]);
    await dialog().find('form').trigger('submit');
    await flushPromises();
    expect(dialog().find('[role="alert"]').text()).toBe(
      'A foto é pequena demais.'
    );
    expect(page.allByTest('chosen-file')).toHaveLength(1);
  });

  it('deletes a photo only after asking', async () => {
    await open();
    await page.byTest('remove-google-photo').trigger('click');
    expect(GoogleBusinessAPI.deletePhoto).not.toHaveBeenCalled();
    expect(dialog().text()).toContain('Apagar esta foto do Google?');
    await dialog().find('form').trigger('submit');
    await flushPromises();
    expect(GoogleBusinessAPI.deletePhoto).toHaveBeenCalledWith(5, 'a');
    expect(photos()).toHaveLength(1);
    expect(page.wrapper.text()).toContain('2 fotos');
    expect(dialog().exists()).toBe(false);
  });

  it('keeps the photo that Google did not delete', async () => {
    GoogleBusinessAPI.deletePhoto.mockRejectedValue(
      refusal('O Google não respondeu.')
    );
    await open();
    await page.byTest('remove-google-photo').trigger('click');
    await dialog().find('form').trigger('submit');
    await flushPromises();
    expect(alert).toHaveBeenCalledWith('O Google não respondeu.');
    expect(photos()).toHaveLength(2);
  });

  it('says when there is none, and why Google did not answer', async () => {
    GoogleBusinessAPI.getPhotos.mockResolvedValue(listed([], null, null));
    await open();
    expect(page.wrapper.text()).toContain('Nenhuma foto da empresa');
    page.wrapper.unmount();
    GoogleBusinessAPI.getPhotos.mockRejectedValue(refusal('Sem acesso.'));
    await open();
    expect(page.wrapper.find('[role="alert"]').text()).toBe('Sem acesso.');
  });
});
