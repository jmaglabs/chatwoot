<script setup>
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import Icon from 'next/icon/Icon.vue';
import {
  referralKind,
  referralPlatform,
  safeAdUrl,
} from './whatsappReferral.js';

// Card of the Click to WhatsApp ad (or post) the customer answered, shown at
// the top of the bubble of the message of the click. The data is the
// `referral` that the WhatsApp Cloud API, Twilio and WAHA put in the message
// content attributes, or the tracked link of a Google ad. A neutral surface as
// wide as the bubble: the picture across the whole card in its own shape (it
// opens the ad; a tall one is cut in the middle to a square), a small "Ad · Instagram"
// tag, the headline, up to three lines of the text and "See ad details",
// which opens the Ad section of the message details. For the width of the
// bubble the card counts as 20rem (contain-intrinsic-inline-size), so a long
// ad text does not stretch the bubble and a short customer text does not
// squeeze the card; on a narrow screen it shrinks with the bubble.
const props = defineProps({
  referral: { type: Object, required: true },
  canShowDetails: { type: Boolean, default: false },
});

const emit = defineEmits(['openDetails']);

const { t } = useI18n();
const hasMediaError = ref(false);

const sourceUrl = computed(() => safeAdUrl(props.referral.sourceUrl));
const platform = computed(() => referralPlatform(props.referral));
const isPost = computed(() => referralKind(props.referral) === 'POST');

const PLATFORM_ICONS = {
  INSTAGRAM: 'i-ri-instagram-fill text-n-ruby-10',
  FACEBOOK: 'i-ri-facebook-circle-fill text-n-blue-10',
  GOOGLE: 'i-ri-google-fill text-n-teal-10',
};
const platformIcon = computed(
  () => PLATFORM_ICONS[platform.value] || 'i-lucide-megaphone text-n-slate-11'
);

const isVideo = computed(
  () =>
    props.referral.mediaType === 'video' ||
    !!props.referral.mediaContentType?.startsWith('video/')
);
// The copy saved by Chatwoot comes first: Meta links stop working after a
// while. A video only has a picture in its thumbnail.
const imageUrl = computed(() =>
  safeAdUrl(
    props.referral.storedThumbnailUrl ||
      props.referral.imageUrl ||
      props.referral.thumbnailUrl ||
      (isVideo.value ? '' : props.referral.mediaUrl)
  )
);

const platformName = computed(() => {
  if (platform.value === 'INSTAGRAM') {
    return t('CONVERSATION.WHATSAPP_REFERRAL.PLATFORMS.INSTAGRAM');
  }
  if (platform.value === 'FACEBOOK') {
    return t('CONVERSATION.WHATSAPP_REFERRAL.PLATFORMS.FACEBOOK');
  }
  if (platform.value === 'GOOGLE') {
    return t('CONVERSATION.WHATSAPP_REFERRAL.PLATFORMS.GOOGLE');
  }
  return '';
});
// "Ad · Instagram": short tag at the top of the card.
const badge = computed(() => {
  const kind = isPost.value
    ? t('CONVERSATION.WHATSAPP_REFERRAL.POST')
    : t('CONVERSATION.WHATSAPP_REFERRAL.AD');
  return platformName.value ? `${kind} · ${platformName.value}` : kind;
});
// Full sentence for the tooltip and screen readers.
const title = computed(() => {
  const name = platformName.value;
  if (isPost.value) {
    return name
      ? t('CONVERSATION.WHATSAPP_REFERRAL.REPLIED_POST_ON', { platform: name })
      : t('CONVERSATION.WHATSAPP_REFERRAL.REPLIED_POST');
  }
  return name
    ? t('CONVERSATION.WHATSAPP_REFERRAL.REPLIED_AD_ON', { platform: name })
    : t('CONVERSATION.WHATSAPP_REFERRAL.REPLIED_AD');
});

// Line breaks of the ad become spaces, so the three lines carry text and not
// half-empty bullet lines.
const bodyText = computed(() =>
  String(props.referral.body || '')
    .replace(/\s*\n+\s*/g, ' ')
    .trim()
);

const detailsLabel = computed(() =>
  isPost.value
    ? t('CONVERSATION.WHATSAPP_REFERRAL.POST_DETAILS')
    : t('CONVERSATION.WHATSAPP_REFERRAL.AD_DETAILS')
);

const mediaLinkAttrs = computed(() =>
  sourceUrl.value
    ? {
        href: sourceUrl.value,
        target: '_blank',
        rel: 'noopener noreferrer',
        title: t('CONVERSATION.WHATSAPP_REFERRAL.OPEN'),
      }
    : {}
);

watch(
  () => props.referral,
  () => {
    hasMediaError.value = false;
  }
);
</script>

<template>
  <div
    class="mb-3 overflow-hidden border rounded-lg w-full [contain:inline-size] [contain-intrinsic-inline-size:20rem] border-n-weak bg-n-solid-1 text-n-slate-12"
    data-testid="whatsapp-referral"
    @click.stop
  >
    <component
      :is="sourceUrl ? 'a' : 'div'"
      v-if="imageUrl && !hasMediaError"
      v-bind="mediaLinkAttrs"
      class="relative block w-full bg-n-alpha-2 [container-type:inline-size]"
      data-testid="whatsapp-referral-media"
    >
      <img
        :src="imageUrl"
        :alt="referral.headline || title"
        class="block object-cover w-full h-auto max-h-[100cqw]"
        loading="lazy"
        @error="hasMediaError = true"
      />
      <span
        v-if="isVideo"
        class="absolute inset-0 flex items-center justify-center pointer-events-none"
        data-testid="whatsapp-referral-play"
      >
        <span
          class="flex items-center justify-center rounded-full size-10 bg-[rgba(0,0,0,0.55)]"
        >
          <Icon icon="i-lucide-play" class="text-white size-5 ms-0.5" />
        </span>
      </span>
    </component>
    <div class="flex flex-col gap-2 p-2.5">
      <span
        class="inline-flex items-center self-start max-w-full gap-1.5 px-1.5 py-0.5 text-xs font-medium leading-4 rounded-md bg-n-alpha-2 text-n-slate-11"
        :title="title"
        :aria-label="title"
        data-testid="whatsapp-referral-title"
      >
        <Icon :icon="platformIcon" class="size-3.5 shrink-0" />
        <span class="min-w-0 break-words">{{ badge }}</span>
      </span>
      <p
        v-if="imageUrl && hasMediaError"
        class="flex items-center gap-1.5 mb-0 text-xs text-n-slate-11"
        data-testid="whatsapp-referral-media-empty"
      >
        <Icon icon="i-lucide-image-off" class="size-3.5 shrink-0" />
        <span class="min-w-0 break-words">
          {{ t('CONVERSATION.WHATSAPP_REFERRAL.MEDIA_UNAVAILABLE') }}
        </span>
      </p>
      <p
        v-if="referral.headline"
        class="mb-0 text-sm font-semibold leading-5 break-words line-clamp-2 text-n-slate-12"
        data-testid="whatsapp-referral-headline"
      >
        {{ referral.headline }}
      </p>
      <p
        v-if="bodyText"
        class="mb-0 text-sm leading-5 break-words line-clamp-3 text-n-slate-11"
        :title="referral.body"
        data-testid="whatsapp-referral-body"
      >
        {{ bodyText }}
      </p>
    </div>
    <div
      v-if="canShowDetails || sourceUrl"
      class="flex flex-wrap items-center justify-between gap-x-3 gap-y-1 px-2.5 py-1.5 border-t border-n-weak"
    >
      <button
        v-if="canShowDetails"
        type="button"
        class="inline-flex items-center min-w-0 gap-1 p-0 text-xs font-medium bg-transparent border-0 cursor-pointer text-n-slate-11 hover:text-n-slate-12 hover:underline"
        data-testid="whatsapp-referral-details"
        @click.stop="emit('openDetails')"
      >
        <Icon icon="i-lucide-info" class="size-3.5 shrink-0" />
        <span class="min-w-0 break-words text-start">{{ detailsLabel }}</span>
      </button>
      <a
        v-if="sourceUrl"
        :href="sourceUrl"
        target="_blank"
        rel="noopener noreferrer"
        class="inline-flex items-center gap-1 text-xs font-medium no-underline shrink-0 text-n-slate-11 hover:text-n-slate-12 hover:underline"
        data-testid="whatsapp-referral-open"
      >
        <span>{{ t('CONVERSATION.WHATSAPP_REFERRAL.OPEN_SHORT') }}</span>
        <Icon icon="i-lucide-external-link" class="size-3.5 shrink-0" />
      </a>
    </div>
  </div>
</template>
