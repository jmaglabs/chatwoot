import { mount } from '@vue/test-utils';
import { createI18n } from 'vue-i18n';
import { createStore } from 'vuex';
import ChannelName from '../ChannelName.vue';
import ptInboxMgmt from 'dashboard/i18n/locale/pt_BR/inboxMgmt.json';
import enInboxMgmt from 'dashboard/i18n/locale/en/inboxMgmt.json';

const store = createStore({
  getters: { 'globalConfig/get': () => ({ apiChannelName: '' }) },
});

const mountName = (props, locale = 'pt_BR') =>
  mount(ChannelName, {
    props,
    global: {
      plugins: [
        store,
        createI18n({
          legacy: false,
          locale,
          messages: { pt_BR: ptInboxMgmt, en: enInboxMgmt },
        }),
      ],
    },
  });

describe('ChannelName', () => {
  it('names a phone call inbox (Twilio) in Portuguese and in English', () => {
    expect(mountName({ channelType: 'Channel::TwilioVoice' }).text()).toBe(
      'Ligações (Twilio)'
    );
    expect(
      mountName({ channelType: 'Channel::TwilioVoice' }, 'en').text()
    ).toBe('Calls (Twilio)');
  });

  it('shows a generic name, never a raw key, for an unknown type', () => {
    const text = mountName({ channelType: 'Channel::Unknown' }).text();

    expect(text).toBe('Canal');
    expect(text).not.toContain('INBOX_MGMT');
    expect(text).not.toContain('undefined');
  });

  it('says that the page of Facebook and Messenger are the same connection', () => {
    expect(mountName({ channelType: 'Channel::FacebookPage' }).text()).toBe(
      'Facebook e Messenger'
    );
    expect(
      mountName({ channelType: 'Channel::FacebookPage' }, 'en').text()
    ).toBe('Facebook and Messenger');
  });

  it('keeps the names of the other channels', () => {
    expect(mountName({ channelType: 'Channel::Whatsapp' }).text()).toBe(
      'WhatsApp'
    );
    expect(mountName({ channelType: 'Channel::Tiktok' }).text()).toBe('TikTok');
    expect(
      mountName({ channelType: 'Channel::TwilioSms', medium: 'sms' }).text()
    ).toBe('SMS Twilio');
    expect(mountName({ channelType: 'Channel::Api' }).text()).toBe(
      'Canal da API'
    );
  });

  it('names every channel model of the app', () => {
    const models = import.meta.glob(
      '../../../../../../../../models/channel/*.rb',
      {
        query: '?raw',
        import: 'default',
        eager: true,
      }
    );
    const types = Object.keys(models).map(
      path =>
        `Channel::${path
          .split('/')
          .pop()
          .replace('.rb', '')
          .split('_')
          .map(word => word[0].toUpperCase() + word.slice(1))
          .join('')}`
    );

    expect(types).toContain('Channel::TwilioVoice');
    types.forEach(channelType => {
      expect(mountName({ channelType }).text()).not.toBe('Canal');
    });
  });
});
