import { flushPromises, mount } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import SharedAttachmentsAPI from 'dashboard/api/sharedAttachments';
import LocationModal from '../LocationModal.vue';
import { dialogStub } from './dialogStub';

const { alert, close } = vi.hoisted(() => ({ alert: vi.fn(), close: vi.fn() }));

vi.mock('dashboard/composables', () => ({ useAlert: alert }));
vi.mock('dashboard/api/sharedAttachments', () => ({
  default: {
    getStatus: vi.fn(),
    sendLocation: vi.fn(),
    resolveMapLink: vi.fn(),
  },
}));

withFullI18n('pt_BR');

const mountModal = async (status = {}) => {
  SharedAttachmentsAPI.getStatus.mockResolvedValue({
    data: {
      can_reply: true,
      kinds: ['location', 'contact'],
      blocked_reason: null,
      ...status,
    },
  });
  const wrapper = mount(LocationModal, {
    props: { conversationId: 12 },
    global: { stubs: { Dialog: dialogStub(close) } },
  });
  wrapper.vm.open();
  await flushPromises();
  return wrapper;
};

const field = (wrapper, id) => wrapper.find(`[data-test-id="${id}"]`);
const type = (wrapper, id, value) =>
  wrapper.get(`input[data-test-id="${id}"]`).setValue(value);
const click = async (wrapper, id) => {
  await field(wrapper, id).trigger('click');
  await flushPromises();
};
const stubGeolocation = getCurrentPosition =>
  vi.stubGlobal('navigator', { geolocation: { getCurrentPosition } });

describe('LocationModal', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    vi.useFakeTimers();
    SharedAttachmentsAPI.sendLocation.mockResolvedValue({ data: {} });
  });
  afterEach(() => {
    vi.useRealTimers();
    vi.unstubAllGlobals();
  });

  it('shows the pasted coordinates before sending them', async () => {
    const wrapper = await mountModal();
    await type(wrapper, 'location-place', '-23.5505, -46.6333');
    await type(wrapper, 'location-name', ' Loja do centro ');
    await type(wrapper, 'location-address', 'Praça da Sé');

    const preview = field(wrapper, 'share-preview').text();
    expect(preview).toContain('Loja do centro');
    expect(preview).toContain('Praça da Sé');
    expect(preview).toContain('-23.5505, -46.6333');
    expect(field(wrapper, 'location-map').attributes('href')).toBe(
      'https://maps.google.com/?q=-23.5505,-46.6333'
    );
    expect(SharedAttachmentsAPI.sendLocation).not.toHaveBeenCalled();

    await click(wrapper, 'confirm');
    expect(SharedAttachmentsAPI.sendLocation).toHaveBeenCalledWith(12, {
      latitude: -23.5505,
      longitude: -46.6333,
      name: 'Loja do centro',
      address: 'Praça da Sé',
    });
    expect(alert).toHaveBeenCalledWith('Localização enviada.');
    expect(close).toHaveBeenCalled();
  });

  it('does not send without a location or with a wrong text', async () => {
    const wrapper = await mountModal();
    await click(wrapper, 'confirm');
    expect(field(wrapper, 'location-error').text()).toBe(
      'Use a sua localização ou cole um link ou as coordenadas.'
    );

    await type(wrapper, 'location-place', '95, 10');
    await click(wrapper, 'confirm');
    expect(field(wrapper, 'location-error').text()).toContain(
      'Coordenadas inválidas'
    );
    expect(SharedAttachmentsAPI.sendLocation).not.toHaveBeenCalled();
  });

  it('opens a short link in the server and keeps a typed name', async () => {
    SharedAttachmentsAPI.resolveMapLink.mockResolvedValue({
      data: {
        url: 'https://www.google.com/maps/place/Mercado/@-23.5,-46.6,17z',
      },
    });
    const wrapper = await mountModal();
    await type(wrapper, 'location-place', 'https://maps.app.goo.gl/AbC');
    expect(field(wrapper, 'confirm').attributes('disabled')).toBeDefined();
    await vi.advanceTimersByTimeAsync(500);
    await flushPromises();

    expect(SharedAttachmentsAPI.resolveMapLink).toHaveBeenCalledWith(
      12,
      'https://maps.app.goo.gl/AbC'
    );
    expect(field(wrapper, 'share-preview').text()).toContain('Mercado');

    await type(wrapper, 'location-name', 'Portão 2');
    await type(wrapper, 'location-place', 'https://maps.app.goo.gl/XyZ');
    await vi.advanceTimersByTimeAsync(500);
    await flushPromises();
    expect(field(wrapper, 'share-preview').text()).toContain('Portão 2');
  });

  it('ignores a short link that answers after another choice', async () => {
    let answer;
    SharedAttachmentsAPI.resolveMapLink.mockReturnValue(
      new Promise(resolve => {
        answer = resolve;
      })
    );
    const wrapper = await mountModal();
    await type(wrapper, 'location-place', 'https://maps.app.goo.gl/AbC');
    await vi.advanceTimersByTimeAsync(500);
    await type(wrapper, 'location-place', '1.5, 2.5');
    answer({ data: { url: 'https://www.google.com/maps/@-23.5,-46.6,17z' } });
    await flushPromises();

    expect(field(wrapper, 'share-preview').text()).toContain('1.5, 2.5');
  });

  it('uses the location of the device and warns when it is approximate', async () => {
    stubGeolocation(success =>
      success({ coords: { latitude: -10, longitude: 20, accuracy: 3200 } })
    );
    const wrapper = await mountModal();
    await click(wrapper, 'location-current');

    expect(field(wrapper, 'share-preview').text()).toContain('-10, 20');
    expect(field(wrapper, 'location-approximate').text()).toContain('3 km');
  });

  it.each([
    [1, 'O navegador não liberou a sua localização'],
    [3, 'Não foi possível obter a sua localização'],
  ])('explains a location error %s', async (code, message) => {
    stubGeolocation((success, failure) =>
      failure({ code, PERMISSION_DENIED: 1 })
    );
    const wrapper = await mountModal();
    await click(wrapper, 'location-current');
    expect(field(wrapper, 'location-error').text()).toContain(message);
  });

  it('explains why it cannot send', async () => {
    let wrapper = await mountModal({ can_reply: false });
    expect(field(wrapper, 'share-outside-window').text()).toContain(
      'Janela de 24 horas fechada'
    );
    expect(field(wrapper, 'confirm').exists()).toBe(false);

    wrapper = await mountModal({ blocked_reason: 'account_paused' });
    expect(field(wrapper, 'share-blocked').text()).toContain('pausados');
    expect(field(wrapper, 'confirm').attributes('disabled')).toBeDefined();
  });

  it('shows the reason of the server and stays open', async () => {
    SharedAttachmentsAPI.sendLocation.mockRejectedValue({
      response: { status: 422, data: { message: 'Contato na blacklist' } },
    });
    const wrapper = await mountModal();
    await type(wrapper, 'location-place', '1.5, 2.5');
    await click(wrapper, 'confirm');
    expect(alert).toHaveBeenCalledWith('Contato na blacklist');
    expect(close).not.toHaveBeenCalled();
  });
});
