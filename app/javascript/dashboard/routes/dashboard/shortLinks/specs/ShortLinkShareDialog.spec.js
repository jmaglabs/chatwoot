import { enableAutoUnmount, flushPromises, mount } from '@vue/test-utils';
import QRCode from 'qrcode';
import ShortLinkShareDialog from '../components/ShortLinkShareDialog.vue';
import { DialogStub, LINKS_BASE, aLink, byId, pending, speak } from './helpers';

vi.mock('qrcode', () => ({ default: { toDataURL: vi.fn() } }));

enableAutoUnmount(afterEach);

const IMAGE = 'data:image/png;base64,QUJD';
const OTHER_IMAGE = 'data:image/png;base64,REVG';
const other = aLink({
  id: 6,
  slug: 'outro',
  short_url: `${LINKS_BASE}/outro`,
  title: 'Outro link',
});

const show = async ({ link = aLink(), options, locale = 'pt_BR' } = {}) => {
  speak(locale);
  const wrapper = mount(ShortLinkShareDialog, {
    global: { stubs: { Dialog: DialogStub, Spinner: true } },
  });
  wrapper.vm.open(link, options);
  await flushPromises();
  return wrapper;
};

describe('ShortLinkShareDialog', () => {
  let downloads;

  beforeEach(() => {
    downloads = [];
    QRCode.toDataURL.mockResolvedValue(IMAGE);
    // A click on a link with "download" saves the file: the test page would
    // try to leave instead.
    vi.spyOn(HTMLAnchorElement.prototype, 'click').mockImplementation(
      function record() {
        downloads.push({ href: this.href, download: this.download });
      }
    );
  });

  afterEach(() => {
    vi.restoreAllMocks();
  });

  it('shows the address, the name and where the link takes', async () => {
    const wrapper = await show();

    expect(byId(wrapper, 'dialog-title').text()).toBe('Compartilhar link');
    expect(byId(wrapper, 'dialog-cancel').text()).toBe('Fechar');
    expect(byId(wrapper, 'dialog-confirm').exists()).toBe(false);
    expect(byId(wrapper, 'short-link-share-url').text()).toBe(
      'links.exemplo.com/promo'
    );
    const texts = byId(wrapper, 'short-link-share')
      .findAll('div > span')
      .map(text => text.text());
    expect(texts).toEqual([
      'Promoção de inverno',
      'links.exemplo.com/promo',
      'Abre: https://www.exemplo.com/pagina',
    ]);
    expect(byId(wrapper, 'short-link-share').text()).toContain(
      'Quem lê o QR code abre este mesmo link, e a leitura entra na contagem de cliques.'
    );
  });

  it('leaves the name out when the link has none', async () => {
    const wrapper = await show({ link: aLink({ title: null }) });

    const texts = byId(wrapper, 'short-link-share')
      .findAll('div > span')
      .map(text => text.text());
    expect(texts).toEqual([
      'links.exemplo.com/promo',
      'Abre: https://www.exemplo.com/pagina',
    ]);
  });

  it('tells that the link was created when it opens after the form', async () => {
    const wrapper = await show({ options: { created: true } });

    expect(byId(wrapper, 'dialog-title').text()).toBe('Link criado');

    wrapper.vm.open(other);
    await flushPromises();

    expect(byId(wrapper, 'dialog-title').text()).toBe('Compartilhar link');
  });

  it('shows the QR code of the whole address', async () => {
    const wrapper = await show();

    expect(QRCode.toDataURL).toHaveBeenCalledTimes(1);
    expect(QRCode.toDataURL).toHaveBeenCalledWith(`${LINKS_BASE}/promo`, {
      width: 1024,
      margin: 2,
      errorCorrectionLevel: 'M',
    });
    const code = byId(wrapper, 'short-link-qr');
    expect(code.attributes('src')).toBe(IMAGE);
    expect(code.attributes('alt')).toBe(
      'QR code do link links.exemplo.com/promo'
    );
    expect(wrapper.find('spinner-stub').exists()).toBe(false);
    expect(wrapper.find('[role="alert"]').exists()).toBe(false);
  });

  it('downloads the QR code once it is ready', async () => {
    const request = pending();
    QRCode.toDataURL.mockReturnValue(request.promise);
    const wrapper = await show();

    expect(byId(wrapper, 'short-link-qr').exists()).toBe(false);
    expect(wrapper.find('spinner-stub').exists()).toBe(true);
    const download = byId(wrapper, 'short-link-qr-download');
    expect(download.text()).toBe('Baixar QR code');
    expect(download.attributes('disabled')).toBeDefined();

    request.answer(IMAGE);
    await flushPromises();

    expect(
      byId(wrapper, 'short-link-qr-download').attributes('disabled')
    ).toBeUndefined();
    await byId(wrapper, 'short-link-qr-download').trigger('click');

    expect(downloads).toEqual([{ href: IMAGE, download: 'qr-code-promo.png' }]);
  });

  it('tells when the QR code could not be made, and the link can still be copied', async () => {
    QRCode.toDataURL.mockRejectedValue(new Error('too long'));
    const wrapper = await show();

    expect(wrapper.get('[role="alert"]').text()).toBe(
      'Não foi possível gerar o QR code.'
    );
    expect(byId(wrapper, 'short-link-qr').exists()).toBe(false);
    expect(wrapper.find('spinner-stub').exists()).toBe(false);
    expect(
      byId(wrapper, 'short-link-qr-download').attributes('disabled')
    ).toBeDefined();

    await byId(wrapper, 'short-link-share-copy').trigger('click');

    expect(wrapper.emitted('copy')).toHaveLength(1);
  });

  it('asks the screen to copy the link', async () => {
    const link = aLink();
    const wrapper = await show({ link });
    const copy = byId(wrapper, 'short-link-share-copy');

    expect(copy.text()).toBe('Copiar link');
    await copy.trigger('click');

    expect(wrapper.emitted('copy')).toEqual([[link]]);
  });

  it('keeps the code of the link opened last', async () => {
    const first = pending();
    QRCode.toDataURL
      .mockReturnValueOnce(first.promise)
      .mockResolvedValueOnce(OTHER_IMAGE);
    const wrapper = await show();

    wrapper.vm.open(other);
    await flushPromises();
    expect(byId(wrapper, 'short-link-qr').attributes('src')).toBe(OTHER_IMAGE);

    first.answer(IMAGE);
    await flushPromises();

    expect(byId(wrapper, 'short-link-qr').attributes('src')).toBe(OTHER_IMAGE);
    expect(byId(wrapper, 'short-link-qr').attributes('alt')).toBe(
      'QR code do link links.exemplo.com/outro'
    );
    expect(byId(wrapper, 'short-link-share-url').text()).toBe(
      'links.exemplo.com/outro'
    );

    await byId(wrapper, 'short-link-qr-download').trigger('click');
    expect(downloads).toEqual([
      { href: OTHER_IMAGE, download: 'qr-code-outro.png' },
    ]);
  });

  it('does not blame the link opened last for the failure of another', async () => {
    const first = pending();
    QRCode.toDataURL
      .mockReturnValueOnce(first.promise)
      .mockResolvedValueOnce(OTHER_IMAGE);
    const wrapper = await show();

    wrapper.vm.open(other);
    await flushPromises();
    first.fail(new Error('failed'));
    await flushPromises();

    expect(wrapper.find('[role="alert"]').exists()).toBe(false);
    expect(byId(wrapper, 'short-link-qr').attributes('src')).toBe(OTHER_IMAGE);
  });

  it('forgets the code of the link shown before', async () => {
    const wrapper = await show();
    const request = pending();
    QRCode.toDataURL.mockReturnValue(request.promise);

    wrapper.vm.open(other);
    await flushPromises();

    expect(byId(wrapper, 'short-link-qr').exists()).toBe(false);
    expect(wrapper.find('spinner-stub').exists()).toBe(true);
  });

  it('has its texts in English', async () => {
    const wrapper = await show({ locale: 'en' });

    expect(byId(wrapper, 'dialog-title').text()).toBe('Share link');
    expect(byId(wrapper, 'dialog-cancel').text()).toBe('Close');
    expect(byId(wrapper, 'short-link-share-copy').text()).toBe('Copy link');
    expect(byId(wrapper, 'short-link-qr').attributes('alt')).toBe(
      'QR code of the link links.exemplo.com/promo'
    );
  });
});
