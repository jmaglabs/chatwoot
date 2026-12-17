<script setup>
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import Icon from 'next/icon/Icon.vue';
import { adPlatform, safeAdUrl } from './whatsappReferral.js';

// Card of the Click to WhatsApp ad (or post) the customer answered, shown at
// the top of the first message bubble. The data is the `referral` that the
// WhatsApp Cloud API, Twilio and WAHA put in the message content attributes.
const props = defineProps({
  referral: { type: Object, required: true },
});

const { t } = useI18n();
const hasMediaError = ref(false);

const sourceUrl = computed(() => safeAdUrl(props.referral.sourceUrl));
const platform = computed(() => adPlatform(props.referral.sourceUrl));
const isPost = computed(() => props.referral.sourceType === 'post');
const isVideo = computed(
  () =>
    props.referral.mediaType === 'video' ||
    !!props.referral.mediaContentType?.startsWith('video/')
);
// The copy saved by Chatwoot comes first: Meta links stop working after a while.
const imageUrl = computed(() =>
  safeAdUrl(
    props.referral.storedThumbnailUrl ||
      props.referral.thumbnailUrl ||
      props.referral.imageUrl ||
      (isVideo.value ? '' : props.referral.mediaUrl)
  )
);
const videoUrl = computed(() =>
  imageUrl.value ? '' : safeAdUrl(props.referral.videoUrl)
);
const hasMedia = computed(
  () => !!(imageUrl.value || videoUrl.value || props.referral.mediaType)
);
const showEmptyMedia = computed(
  () => hasMediaError.value || (!imageUrl.value && !videoUrl.value)
);

const platformName = computed(() => {
  if (platform.value === 'INSTAGRAM') {
    return t('CONVERSATION.WHATSAPP_REFERRAL.PLATFORMS.INSTAGRAM');
  }
  if (platform.value === 'FACEBOOK') {
    return t('CONVERSATION.WHATSAPP_REFERRAL.PLATFORMS.FACEBOOK');
  }
  return '';
});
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
const platformIcon = computed(() => {
  if (platform.value === 'INSTAGRAM') return 'i-ri-instagram-fill';
  if (platform.value === 'FACEBOOK') return 'i-ri-facebook-circle-fill';
  return 'i-lucide-megaphone';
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
    class="block mb-2 overflow-hidden no-underline border border-l-4 rounded-lg w-72 max-w-full text-n-slate-12 border-n-blue-4 border-l-n-blue-9 bg-n-blue-2 hover:no-underline"
    :class="{ 'cursor-pointer hover:bg-n-blue-3': sourceUrl }"
    data-testid="whatsapp-referral"
    @click.stop
  >
    <div class="flex flex-col gap-2 p-2.5">
      <div
        class="flex items-center gap-1.5 text-xs font-semibold tracking-wide uppercase text-n-blue-11"
        data-testid="whatsapp-referral-title"
      >
        <Icon :icon="platformIcon" class="size-4 shrink-0" />
        <span class="min-w-0 truncate">{{ title }}</span>
      </div>
      <div
        v-if="hasMedia"
        class="relative overflow-hidden rounded-md bg-n-alpha-2 aspect-video"
      >
        <div
          v-if="showEmptyMedia"
          class="flex flex-col items-center justify-center w-full h-full gap-1 text-xs text-n-slate-11"
          data-testid="whatsapp-referral-media-empty"
        >
          <Icon icon="i-lucide-image-off" class="size-5" />
          <span>{{
            t('CONVERSATION.WHATSAPP_REFERRAL.MEDIA_UNAVAILABLE')
          }}</span>
        </div>
        <video
          v-else-if="videoUrl"
          :src="videoUrl"
          muted
          preload="metadata"
          class="object-cover w-full h-full"
          @error="hasMediaError = true"
        />
        <img
          v-else
          :src="imageUrl"
          :alt="referral.headline || title"
          class="object-cover w-full h-full"
          loading="lazy"
          @error="hasMediaError = true"
        />
        <div
          v-if="isVideo && !showEmptyMedia"
          class="absolute inset-0 flex items-center justify-center pointer-events-none"
          data-testid="whatsapp-referral-play"
        >
          <div
            class="flex items-center justify-center rounded-full size-11 bg-n-alpha-black2"
          >
            <Icon icon="i-lucide-play" class="text-white size-5 ms-0.5" />
          </div>
        </div>
      </div>
      <p
        v-if="referral.headline"
        class="mb-0 font-semibold break-words text-n-slate-12"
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
