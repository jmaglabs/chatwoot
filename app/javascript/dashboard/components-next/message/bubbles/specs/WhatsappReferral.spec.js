import { mount } from '@vue/test-utils';
import { createI18n } from 'vue-i18n';
import WhatsappReferral from '../Text/WhatsappReferral.vue';
import {
  adPlatform,
  referralKind,
  referralPlatform,
  safeAdUrl,
} from '../Text/whatsappReferral.js';

const i18n = createI18n({
  legacy: false,
  locale: 'en',
  messages: {
    en: {
      CONVERSATION: {
        WHATSAPP_REFERRAL: {
          AD: 'Ad',
          POST: 'Post',
          AD_DETAILS: 'See ad details',
          POST_DETAILS: 'See post details',
          OPEN_SHORT: 'Open ad',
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

const mountCard = (referral, props = {}) =>
  mount(WhatsappReferral, {
    props: { referral, ...props },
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

  it('takes the platform the referral tells before the link', () => {
    expect(referralPlatform({ platform: 'instagram' })).toBe('INSTAGRAM');
    expect(referralPlatform({ platform: 'facebook' })).toBe('FACEBOOK');
    expect(referralPlatform({ platform: 'google' })).toBe('GOOGLE');
    expect(referralPlatform({ sourceUrl: 'https://fb.me/abc' })).toBe(
      'FACEBOOK'
    );
    expect(referralPlatform({})).toBeNull();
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

    const media = find(wrapper, 'whatsapp-referral-media');
    expect(media.element.tagName).toBe('A');
    expect(media.attributes('href')).toBe('https://fb.me/anuncio-teste');
    expect(media.attributes('target')).toBe('_blank');
    expect(media.attributes('rel')).toContain('noopener');
    const badge = find(wrapper, 'whatsapp-referral-title');
    expect(badge.text()).toBe('Ad · Facebook');
    expect(badge.attributes('title')).toBe('Replied to an ad on Facebook');
    const open = find(wrapper, 'whatsapp-referral-open');
    expect(open.attributes('href')).toBe('https://fb.me/anuncio-teste');
    expect(open.attributes('target')).toBe('_blank');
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

    expect(find(wrapper, 'whatsapp-referral-open').exists()).toBe(false);
    expect(find(wrapper, 'whatsapp-referral-title').text()).toBe('Ad · Google');
    expect(wrapper.find('[icon^="i-ri-google-fill"]').exists()).toBe(true);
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
      'Ad · Instagram'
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

    expect(find(wrapper, 'whatsapp-referral-media').element.tagName).toBe(
      'DIV'
    );
    expect(find(wrapper, 'whatsapp-referral-title').text()).toBe('Ad');
    await wrapper.find('img').trigger('error');

    expect(find(wrapper, 'whatsapp-referral-media-empty').text()).toBe(
      'Ad media unavailable'
    );
    // Only a line of text: no empty box where the picture was.
    expect(find(wrapper, 'whatsapp-referral-media').exists()).toBe(false);
    expect(wrapper.find('img').exists()).toBe(false);
  });

  it('puts the picture across the whole card, as wide as the bubble', () => {
    const wrapper = mountCard({
      sourceType: 'ad',
      sourceUrl: 'https://www.instagram.com/p/teste',
      mediaType: 'video',
      thumbnailUrl: 'https://cdn.example.com/vertical.jpg',
    });

    const card = wrapper.find('[data-testid="whatsapp-referral"]');
    expect(card.classes()).toContain('w-full');
    expect(card.classes()).not.toContain('w-80');
    const media = find(wrapper, 'whatsapp-referral-media');
    expect(card.element.firstElementChild).toBe(media.element);
    expect(media.classes()).toContain('w-full');
    const img = wrapper.find('img');
    expect(img.classes()).toEqual(
      expect.arrayContaining(['w-full', 'h-auto', 'object-cover'])
    );
    expect(img.classes()).not.toContain('object-contain');
  });

  it('names posts and leaves out the media box without media', () => {
    const wrapper = mountCard({
      sourceType: 'post',
      body: 'Post fictício',
      mediaType: 'video',
      videoUrl: 'https://www.facebook.com/reel/teste',
    });

    expect(find(wrapper, 'whatsapp-referral-title').text()).toBe('Post');
    expect(wrapper.find('img').exists()).toBe(false);
    expect(find(wrapper, 'whatsapp-referral-media-empty').exists()).toBe(false);
    expect(wrapper.find('video').exists()).toBe(false);
  });

  it('joins the lines of the text and keeps the details action discreet', async () => {
    const wrapper = mountCard(
      {
        sourceType: 'ad',
        sourceUrl: 'https://www.instagram.com/p/teste',
        body: 'Primeira linha\n\n• Item um\n• Item dois',
      },
      { canShowDetails: true }
    );

    expect(find(wrapper, 'whatsapp-referral-body').text()).toBe(
      'Primeira linha • Item um • Item dois'
    );
    const details = find(wrapper, 'whatsapp-referral-details');
    expect(details.text()).toBe('See ad details');
    await details.trigger('click');
    expect(wrapper.emitted('openDetails')).toHaveLength(1);
  });

  it('hides the details action when it cannot open', () => {
    const wrapper = mountCard({ sourceType: 'post', body: 'Post fictício' });

    expect(find(wrapper, 'whatsapp-referral-details').exists()).toBe(false);
  });
});
