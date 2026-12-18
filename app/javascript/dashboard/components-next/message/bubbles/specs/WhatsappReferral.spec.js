import { mount } from '@vue/test-utils';
import { createI18n } from 'vue-i18n';
import WhatsappReferral from '../Text/WhatsappReferral.vue';
import {
  adPlatform,
  referralKind,
  safeAdUrl,
} from '../Text/whatsappReferral.js';

const i18n = createI18n({
  legacy: false,
  locale: 'en',
  messages: {
    en: {
      CONVERSATION: {
        WHATSAPP_REFERRAL: {
          REPLIED_AD: 'Replied to an ad',
          REPLIED_AD_ON: 'Replied to an ad on {platform}',
          REPLIED_POST: 'Replied to a post',
          REPLIED_POST_ON: 'Replied to a post on {platform}',
          PLATFORMS: {
            FACEBOOK: 'Facebook',
            INSTAGRAM: 'Instagram',
            GOOGLE: 'Google',
          },
          MEDIA_UNAVAILABLE: 'Ad media unavailable',
          OPEN: 'Open the ad',
        },
      },
    },
  },
});

const mountCard = referral =>
  mount(WhatsappReferral, {
    props: { referral },
    global: { plugins: [i18n], stubs: { Icon: true } },
  });

const find = (wrapper, id) => wrapper.find(`[data-testid="${id}"]`);

describe('whatsappReferral helpers', () => {
  it('accepts only web links', () => {
    expect(safeAdUrl('https://example.com/a')).toBe('https://example.com/a');
    expect(safeAdUrl('ftp://example.com/a')).toBe('');
    expect(safeAdUrl('data:text/html,teste')).toBe('');
    expect(safeAdUrl(undefined)).toBe('');
  });

  it('finds the platform from the link', () => {
    expect(adPlatform('https://www.instagram.com/p/abc')).toBe('INSTAGRAM');
    expect(adPlatform('https://fb.me/abc')).toBe('FACEBOOK');
    expect(adPlatform('https://m.facebook.com/ads/1')).toBe('FACEBOOK');
    expect(adPlatform('https://ig.me/abc')).toBe('INSTAGRAM');
    expect(adPlatform('https://m.me/abc')).toBe('FACEBOOK');
    expect(adPlatform('https://notfacebook.com/x')).toBeNull();
    expect(adPlatform('')).toBeNull();
  });

  it('tells ads from posts', () => {
    expect(referralKind({ sourceType: 'post', ctwaClid: 'x' })).toBe('POST');
    expect(referralKind({ sourceType: 'AD' })).toBe('AD');
    expect(referralKind({ ctwaClid: 'clique-1' })).toBe('AD');
    expect(referralKind({})).toBe('POST');
  });
});

describe('WhatsappReferral', () => {
  it('shows a Facebook ad as a link with picture, headline and text', () => {
    const wrapper = mountCard({
      sourceType: 'ad',
      sourceUrl: 'https://fb.me/anuncio-teste',
      headline: 'Promoção de teste',
      body: 'Texto fictício do anúncio',
      mediaType: 'image',
      imageUrl: 'https://cdn.example.com/a.jpg',
    });

    const card = find(wrapper, 'whatsapp-referral');
    expect(card.element.tagName).toBe('A');
    expect(card.attributes('href')).toBe('https://fb.me/anuncio-teste');
    expect(card.attributes('rel')).toContain('noopener');
    expect(find(wrapper, 'whatsapp-referral-title').text()).toBe(
      'Replied to an ad on Facebook'
    );
    expect(wrapper.find('img').attributes('src')).toBe(
      'https://cdn.example.com/a.jpg'
    );
    expect(wrapper.text()).toContain('Promoção de teste');
    expect(wrapper.text()).toContain('Texto fictício do anúncio');
  });

  it('names the Google ad of a tracked link', () => {
    const wrapper = mountCard({
      sourceType: 'ad',
      platform: 'google',
      sourceId: '600100',
      headline: 'Campanha de teste',
    });

    expect(find(wrapper, 'whatsapp-referral').element.tagName).toBe('DIV');
    expect(find(wrapper, 'whatsapp-referral-title').text()).toBe(
      'Replied to an ad on Google'
    );
    expect(wrapper.find('[icon="i-ri-google-fill"]').exists()).toBe(true);
    expect(wrapper.text()).toContain('Campanha de teste');
  });

  it('prefers the copy saved by Chatwoot and marks videos', () => {
    const wrapper = mountCard({
      sourceType: 'ad',
      sourceUrl: 'https://www.instagram.com/p/teste',
      mediaType: 'video',
      thumbnailUrl: 'https://cdn.example.com/thumb.jpg',
      videoUrl: 'https://cdn.example.com/v.mp4',
      storedThumbnailUrl: 'https://chat.example.com/rails/active_storage/x',
    });

    expect(find(wrapper, 'whatsapp-referral-title').text()).toBe(
      'Replied to an ad on Instagram'
    );
    expect(wrapper.find('img').attributes('src')).toBe(
      'https://chat.example.com/rails/active_storage/x'
    );
    expect(wrapper.find('video').exists()).toBe(false);
    expect(find(wrapper, 'whatsapp-referral-play').exists()).toBe(true);
  });

  it('shows the empty state when the picture is broken', async () => {
    const wrapper = mountCard({
      ctwaClid: 'clique-teste',
      headline: 'Promoção de teste',
      imageUrl: 'https://cdn.example.com/expirado.jpg',
    });

    expect(find(wrapper, 'whatsapp-referral').element.tagName).toBe('DIV');
    expect(find(wrapper, 'whatsapp-referral-title').text()).toBe(
      'Replied to an ad'
    );
    await wrapper.find('img').trigger('error');

    expect(find(wrapper, 'whatsapp-referral-media-empty').text()).toBe(
      'Ad media unavailable'
    );
  });

  it('names posts and leaves out the media box without media', () => {
    const wrapper = mountCard({
      sourceType: 'post',
      body: 'Post fictício',
      mediaType: 'video',
      videoUrl: 'https://www.facebook.com/reel/teste',
    });

    expect(find(wrapper, 'whatsapp-referral-title').text()).toBe(
      'Replied to a post'
    );
    expect(wrapper.find('img').exists()).toBe(false);
    expect(find(wrapper, 'whatsapp-referral-media-empty').exists()).toBe(false);
    expect(wrapper.find('video').exists()).toBe(false);
  });
});
