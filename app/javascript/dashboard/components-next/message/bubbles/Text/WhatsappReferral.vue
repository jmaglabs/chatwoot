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
// content attributes, or the tracked link of a Google ad. There is no player: the card opens the ad.
const props = defineProps({
  referral: { type: Object, required: true },
});

const { t } = useI18n();
const hasMediaError = ref(false);

const sourceUrl = computed(() => safeAdUrl(props.referral.sourceUrl));
const platform = computed(() => referralPlatform(props.referral));

const FACEBOOK_LOOK = {
  icon: 'i-ri-facebook-circle-fill',
  card: 'border-l-n-blue-9 bg-n-blue-2',
  hover: 'hover:bg-n-blue-3',
  title: 'text-n-blue-11',
};
const LOOKS = {
  INSTAGRAM: {
    icon: 'i-ri-instagram-fill',
    card: 'border-l-n-ruby-9 bg-n-ruby-2',
    hover: 'hover:bg-n-ruby-3',
    title: 'text-n-ruby-11',
  },
  GOOGLE: {
    icon: 'i-ri-google-fill',
    card: 'border-l-n-teal-9 bg-n-teal-2',
    hover: 'hover:bg-n-teal-3',
    title: 'text-n-teal-11',
  },
};
const look = computed(() => LOOKS[platform.value] || FACEBOOK_LOOK);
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
const title = computed(() => {
  const name = platformName.value;
  if (referralKind(props.referral) === 'POST') {
    return name
      ? t('CONVERSATION.WHATSAPP_REFERRAL.REPLIED_POST_ON', { platform: name })
      : t('CONVERSATION.WHATSAPP_REFERRAL.REPLIED_POST');
  }
  return name
    ? t('CONVERSATION.WHATSAPP_REFERRAL.REPLIED_AD_ON', { platform: name })
    : t('CONVERSATION.WHATSAPP_REFERRAL.REPLIED_AD');
});

watch(
  () => props.referral,
  () => {
    hasMediaError.value = false;
  }
);
</script>

<template>
  <component
    :is="sourceUrl ? 'a' : 'div'"
    :href="sourceUrl || undefined"
    :target="sourceUrl ? '_blank' : undefined"
    :rel="sourceUrl ? 'noopener noreferrer' : undefined"
    :title="sourceUrl ? t('CONVERSATION.WHATSAPP_REFERRAL.OPEN') : undefined"
    class="block mb-2 overflow-hidden no-underline border-l-[3px] rounded-lg w-80 max-w-full text-n-slate-12 hover:no-underline"
    :class="[look.card, sourceUrl && ['cursor-pointer', look.hover]]"
    data-testid="whatsapp-referral"
    @click.stop
  >
    <div class="flex flex-col gap-2 p-2.5">
      <div
        class="flex items-start gap-1.5 text-xs font-semibold leading-4 tracking-wide uppercase"
        :class="look.title"
        data-testid="whatsapp-referral-title"
      >
        <Icon :icon="look.icon" class="size-4 shrink-0" />
        <span class="min-w-0 break-words">{{ title }}</span>
      </div>
      <div v-if="imageUrl" class="relative overflow-hidden rounded-md">
        <div
          v-if="hasMediaError"
          class="flex flex-col items-center justify-center w-full h-24 gap-1 text-xs bg-n-alpha-2 text-n-slate-11"
          data-testid="whatsapp-referral-media-empty"
        >
          <Icon icon="i-lucide-image-off" class="size-5" />
          <span>{{
            t('CONVERSATION.WHATSAPP_REFERRAL.MEDIA_UNAVAILABLE')
          }}</span>
        </div>
        <template v-else>
          <img
            :src="imageUrl"
            :alt="referral.headline || title"
            class="block object-cover w-full max-h-40 bg-n-alpha-2"
            loading="lazy"
            @error="hasMediaError = true"
          />
          <div
            v-if="isVideo"
            class="absolute inset-0 flex items-center justify-center pointer-events-none"
            data-testid="whatsapp-referral-play"
          >
            <div
              class="flex items-center justify-center rounded-full size-11 bg-n-alpha-black2"
            >
              <Icon icon="i-lucide-play" class="text-white size-5 ms-0.5" />
            </div>
          </div>
        </template>
      </div>
      <p
        v-if="referral.headline"
        class="mb-0 font-bold break-words text-n-slate-12"
      >
        {{ referral.headline }}
      </p>
      <p
        v-if="referral.body"
        class="mb-0 whitespace-pre-line break-words line-clamp-3 text-n-slate-11"
      >
        {{ referral.body }}
      </p>
    </div>
  </component>
</template>
