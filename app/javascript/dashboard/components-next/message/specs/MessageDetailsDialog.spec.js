import { flushPromises, mount } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import { useAlert } from 'dashboard/composables';
import { copyTextToClipboard } from 'shared/helpers/clipboard';
import MessageDetailsAPI from 'dashboard/api/messageDetails';
import MessageDetailsDialog from '../MessageDetailsDialog.vue';

const dialogMethods = vi.hoisted(() => ({ open: vi.fn(), close: vi.fn() }));

vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));
vi.mock('shared/helpers/clipboard', () => ({
  copyTextToClipboard: vi.fn(() => Promise.resolve()),
}));
vi.mock('dashboard/api/messageDetails', () => ({
  default: { get: vi.fn() },
}));
vi.mock('dashboard/components-next/dialog/Dialog.vue', () => ({
  default: {
    name: 'Dialog',
    props: ['title', 'cancelButtonLabel'],
    emits: ['close'],
    template: '<div><slot /></div>',
    methods: dialogMethods,
  },
}));

withFullI18n('en');

// Fictitious data only.
const failed = {
  id: 501,
  conversation_id: 42,
  source_id: 'wamid.FAKE123',
  message_type: 'outgoing',
  private: false,
  status: 'failed',
  external_error: '131047: Re-engagement message',
  channel: {
    type: 'Channel::Whatsapp',
    provider: 'whatsapp_cloud',
    inbox_id: 3,
    inbox_name: 'Caixa Teste',
  },
  author: { kind: 'ai', name: 'Assistente Teste', via: 'followup' },
  timeline: [
    { key: 'created', at: 1767261600 },
    { key: 'sent_to_platform', at: null },
    { key: 'failed', at: null },
  ],
  edited: false,
  deleted: false,
};

const received = {
  ...failed,
  id: 502,
  source_id: null,
  message_type: 'incoming',
  status: 'received',
  external_error: null,
  author: { kind: 'contact', name: 'Contato Teste', id: 9 },
  timeline: [{ key: 'received', at: 1767261600 }],
  read_by: [
    { id: 7, name: 'Agente Teste A', at: 1767261660 },
    { id: 8, name: 'Agente Teste B', at: 1767261720 },
  ],
};

// A made-up Instagram ad with a video, its campaign already synced.
const fromAd = {
  ...received,
  id: 503,
  source_id: 'wamid.HBgNNTUyMjk4ODE5MzA3NRUCABIYIEFDQ0RFQTESTE==',
  ad: {
    platform: 'instagram',
    kind: 'ad',
    source_id: '120000000000000001',
    ctwa_clid: 'ARTESTE_clid_0000000000000000000000000000000000_fim',
    headline: '[TESTE] Fale pelo Zap',
    body: '[TESTE] Linha 1\nLinha 2',
    media_type: 'video',
    picture_url: 'https://example.com/thumb.jpg',
    video_url: 'https://example.com/video.mp4',
    source_url: 'https://www.instagram.com/p/TESTE123/',
    ad_name: '[TESTE] Anúncio',
    campaign_name: '[TESTE] Campanha',
    campaign_id: '7001',
    adset_name: '[TESTE] Conjunto',
    adset_id: '8001',
  },
};

const mounted = [];
const renderDialog = async () => {
  const wrapper = mount(MessageDetailsDialog, {
    props: { conversationId: 42, messageId: 501 },
    global: { directives: { tooltip: {} } },
  });
  mounted.push(wrapper);
  wrapper.vm.open();
  await flushPromises();
  return wrapper;
};

const byTestId = (wrapper, id) => wrapper.find(`[data-test-id="${id}"]`);

describe('MessageDetailsDialog', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    MessageDetailsAPI.get.mockResolvedValue({ data: failed });
  });

  afterEach(() => {
    mounted.splice(0).forEach(wrapper => wrapper.unmount());
  });

  it('opens the dialog and loads the message details', async () => {
    await renderDialog();

    expect(dialogMethods.open).toHaveBeenCalled();
    expect(MessageDetailsAPI.get).toHaveBeenCalledWith(42, 501);
  });

  it('shows the status, the failure reason, the ids and the origin', async () => {
    const wrapper = await renderDialog();

    expect(byTestId(wrapper, 'message-details-status').text()).toBe('Failed');
    expect(byTestId(wrapper, 'message-details-error').text()).toContain(
      '131047: Re-engagement message'
    );
    expect(byTestId(wrapper, 'message-details-id').text()).toBe('501');
    expect(byTestId(wrapper, 'message-details-source-id').text()).toBe(
      'wamid.FAKE123'
    );
    expect(wrapper.text()).toContain('WhatsApp (official API)');
    expect(wrapper.text()).toContain('Caixa Teste');
    expect(byTestId(wrapper, 'message-details-author').text()).toBe(
      'AI agent · Assistente Teste'
    );
    expect(wrapper.text()).toContain('CRM follow-up');
  });

  it('names a phone call inbox (Twilio) by its channel', async () => {
    MessageDetailsAPI.get.mockResolvedValue({
      data: {
        ...failed,
        channel: { type: 'Channel::TwilioVoice', inbox_id: 4 },
      },
    });
    const wrapper = await renderDialog();

    expect(wrapper.text()).toContain('Calls (Twilio)');
    expect(wrapper.text()).not.toContain('TwilioVoice');
  });

  it('marks steps without a saved time as not recorded', async () => {
    const wrapper = await renderDialog();
    const steps = byTestId(wrapper, 'message-details-timeline').findAll('li');

    expect(steps).toHaveLength(3);
    expect(steps[0].text()).not.toContain('Not recorded');
    expect(steps[1].text()).toContain('Not recorded');
    expect(steps[2].text()).toContain('Not recorded');
  });

  it('hides the platform id, error and via when there is no data', async () => {
    MessageDetailsAPI.get.mockResolvedValue({ data: received });
    const wrapper = await renderDialog();

    expect(byTestId(wrapper, 'message-details-status').text()).toBe(
      'Received from the customer'
    );
    expect(byTestId(wrapper, 'message-details-error').exists()).toBe(false);
    expect(byTestId(wrapper, 'message-details-source-id').exists()).toBe(false);
    expect(byTestId(wrapper, 'copy-source-id').exists()).toBe(false);
    expect(wrapper.text()).not.toContain('Sent through');
  });

  it('lists the teammates who read the message', async () => {
    MessageDetailsAPI.get.mockResolvedValue({ data: received });
    const wrapper = await renderDialog();
    const section = byTestId(wrapper, 'message-details-read-by');
    const readers = section.findAll('li');

    expect(section.text()).toContain('Read by teammates');
    expect(readers).toHaveLength(2);
    expect(readers[0].text()).toContain('Agente Teste A');
    expect(readers[1].text()).toContain('Agente Teste B');
    expect(section.text()).not.toContain('Not recorded');
  });

  it('shows not recorded when no teammate read is saved', async () => {
    MessageDetailsAPI.get.mockResolvedValue({
      data: { ...received, read_by: [] },
    });
    const wrapper = await renderDialog();
    const section = byTestId(wrapper, 'message-details-read-by');

    expect(section.findAll('li')).toHaveLength(0);
    expect(section.text()).toContain('Not recorded');
  });

  it('hides the read section when the server does not send it', async () => {
    const wrapper = await renderDialog();

    expect(byTestId(wrapper, 'message-details-read-by').exists()).toBe(false);
  });

  it('copies the ids', async () => {
    const wrapper = await renderDialog();

    await byTestId(wrapper, 'copy-source-id').trigger('click');
    await flushPromises();

    expect(copyTextToClipboard).toHaveBeenCalledWith('wamid.FAKE123');
    expect(useAlert).toHaveBeenCalledWith('Copied to the clipboard');
  });

  it('shows the ad behind the message, open, with the technical ids closed', async () => {
    MessageDetailsAPI.get.mockResolvedValue({ data: fromAd });
    const wrapper = await renderDialog();
    const section = byTestId(wrapper, 'message-details-ad-section');

    expect(section.attributes('data-open')).toBe('true');
    expect(section.text()).toContain('Came from an ad on Instagram');
    expect(byTestId(wrapper, 'message-details-ad-headline').text()).toBe(
      '[TESTE] Fale pelo Zap'
    );
    expect(byTestId(wrapper, 'message-details-ad-body').text()).toBe(
      '[TESTE] Linha 1\nLinha 2'
    );
    expect(section.text()).toContain('Video');
    expect(byTestId(wrapper, 'message-details-ad-play').exists()).toBe(true);
    expect(
      byTestId(wrapper, 'message-details-ad-preview').attributes('href')
    ).toBe('https://example.com/video.mp4');
    expect(
      byTestId(wrapper, 'message-details-ad-url').attributes()
    ).toMatchObject({
      href: 'https://www.instagram.com/p/TESTE123/',
      target: '_blank',
      rel: 'noopener noreferrer',
    });
    expect(byTestId(wrapper, 'message-details-ad-campaign').text()).toContain(
      '[TESTE] Campanha'
    );
    expect(byTestId(wrapper, 'message-details-ad-campaign').text()).toContain(
      'ID 7001'
    );
    expect(byTestId(wrapper, 'message-details-ad-adset').text()).toContain(
      '[TESTE] Conjunto'
    );
    expect(byTestId(wrapper, 'message-details-ad-no-campaign').exists()).toBe(
      false
    );
    expect(
      byTestId(wrapper, 'message-details-ids-section').attributes('data-open')
    ).toBe('false');
  });

  it('shortens long ids, opens them on click and copies the full value', async () => {
    MessageDetailsAPI.get.mockResolvedValue({ data: fromAd });
    const wrapper = await renderDialog();
    const clid = byTestId(wrapper, 'message-details-ad-clid');

    expect(clid.text()).toBe('ARTESTE_clid_0…0000_fim');
    await clid.trigger('click');
    expect(clid.text()).toBe(fromAd.ad.ctwa_clid);

    await byTestId(wrapper, 'copy-ad-clid').trigger('click');
    await byTestId(wrapper, 'copy-ad-id').trigger('click');
    await flushPromises();

    expect(copyTextToClipboard).toHaveBeenCalledWith(fromAd.ad.ctwa_clid);
    expect(copyTextToClipboard).toHaveBeenCalledWith('120000000000000001');
  });

  it('shows a dash and a hint when the campaign was not synced', async () => {
    MessageDetailsAPI.get.mockResolvedValue({
      data: {
        ...fromAd,
        ad: {
          ...fromAd.ad,
          platform: null,
          media_type: null,
          picture_url: null,
          video_url: null,
          source_url: null,
          ad_name: null,
          campaign_name: null,
          campaign_id: null,
          adset_name: null,
          adset_id: null,
        },
      },
    });
    const wrapper = await renderDialog();

    expect(wrapper.text()).toContain('Came from an ad');
    expect(byTestId(wrapper, 'message-details-ad-campaign').text()).toContain(
      '—'
    );
    expect(byTestId(wrapper, 'message-details-ad-no-campaign').exists()).toBe(
      true
    );
    expect(byTestId(wrapper, 'message-details-ad-preview').exists()).toBe(
      false
    );
    expect(byTestId(wrapper, 'message-details-ad-url').exists()).toBe(false);
  });

  it('has no ad section for other messages and keeps the ids open', async () => {
    const wrapper = await renderDialog();

    expect(byTestId(wrapper, 'message-details-ad-section').exists()).toBe(
      false
    );
    expect(
      byTestId(wrapper, 'message-details-ids-section').attributes('data-open')
    ).toBe('true');
  });

  it('closes and opens a section from its header', async () => {
    const wrapper = await renderDialog();
    const toggle = byTestId(wrapper, 'message-details-timeline-section-toggle');

    expect(toggle.attributes('aria-expanded')).toBe('true');
    await toggle.trigger('click');
    expect(toggle.attributes('aria-expanded')).toBe('false');
    expect(
      byTestId(wrapper, 'message-details-timeline-section').attributes(
        'data-open'
      )
    ).toBe('false');
  });

  it('shows an error when the details cannot be loaded', async () => {
    MessageDetailsAPI.get.mockRejectedValue(new Error('403'));
    const wrapper = await renderDialog();

    expect(wrapper.find('[role="alert"]').exists()).toBe(true);
    expect(byTestId(wrapper, 'message-details').exists()).toBe(false);
  });
});
