<script setup>
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import MessageDetailsRow from './MessageDetailsRow.vue';
import { safeAdUrl } from '../bubbles/Text/whatsappReferral.js';

// "Anúncio" block of "Ver detalhes da mensagem": everything the server knows
// about the ad (or post) behind the message (Messages::AdDetails). Campaign
// and ad set only come when the spend sync already saved them; nothing here
// calls Meta or Google.
const props = defineProps({
  ad: { type: Object, required: true },
});

const { t } = useI18n();
const hasMediaError = ref(false);

watch(
  () => props.ad,
  () => {
    hasMediaError.value = false;
  }
);

const LOOKS = {
  instagram: {
    icon: 'i-ri-instagram-fill',
    accent: 'text-n-ruby-11',
    chip: 'bg-n-ruby-3 text-n-ruby-11',
  },
  facebook: {
    icon: 'i-ri-facebook-circle-fill',
    accent: 'text-n-blue-11',
    chip: 'bg-n-blue-3 text-n-blue-11',
  },
  google: {
    icon: 'i-ri-google-fill',
    accent: 'text-n-teal-11',
    chip: 'bg-n-teal-3 text-n-teal-11',
  },
};
const DEFAULT_LOOK = {
  icon: 'i-lucide-megaphone',
  accent: 'text-n-slate-11',
  chip: 'bg-n-slate-3 text-n-slate-12',
};

const look = computed(() => LOOKS[props.ad.platform] || DEFAULT_LOOK);
const isPost = computed(() => props.ad.kind === 'post');
const isVideo = computed(() => props.ad.media_type === 'video');

const platformName = computed(() =>
  LOOKS[props.ad.platform]
    ? t(`MESSAGE_DETAILS.AD.PLATFORMS.${props.ad.platform.toUpperCase()}`)
    : ''
);

const title = computed(() => {
  const platform = platformName.value;
  if (isPost.value) {
    return platform
      ? t('MESSAGE_DETAILS.AD.POST_TITLE_ON', { platform })
      : t('MESSAGE_DETAILS.AD.POST_TITLE');
  }
  return platform
    ? t('MESSAGE_DETAILS.AD.TITLE_ON', { platform })
    : t('MESSAGE_DETAILS.AD.TITLE');
});

const sourceUrl = computed(() => safeAdUrl(props.ad.source_url));
const videoUrl = computed(() => safeAdUrl(props.ad.video_url));
const pictureUrl = computed(() => safeAdUrl(props.ad.picture_url));
// The picture opens the video when Meta sent it, else the ad itself.
const previewLink = computed(() =>
  isVideo.value && videoUrl.value ? videoUrl.value : sourceUrl.value
);
const hasPreview = computed(() => !!pictureUrl.value || isVideo.value);

const kindLabel = computed(() =>
  t(`MESSAGE_DETAILS.AD.KINDS.${isPost.value ? 'POST' : 'AD'}`)
);
const mediaLabel = computed(() => {
  const type = String(props.ad.media_type || '').toUpperCase();
  return ['IMAGE', 'VIDEO'].includes(type)
    ? t(`MESSAGE_DETAILS.AD.MEDIA_TYPES.${type}`)
    : '';
});

const idHint = id => (id ? t('MESSAGE_DETAILS.AD.FIELDS.ID', { id }) : '');
const hasCampaign = computed(
  () =>
    !!(
      props.ad.campaign_name ||
      props.ad.campaign_id ||
      props.ad.adset_name ||
      props.ad.adset_id
    )
);
</script>

<template>
  <div class="flex flex-col min-w-0 gap-3" data-test-id="message-details-ad">
    <div
      class="flex flex-col min-w-0 gap-3 p-3 rounded-lg sm:flex-row bg-n-alpha-2"
    >
      <component
        :is="previewLink ? 'a' : 'div'"
        v-if="hasPreview"
        :href="previewLink || undefined"
        :target="previewLink ? '_blank' : undefined"
        :rel="previewLink ? 'noopener noreferrer' : undefined"
        :title="
          previewLink
            ? isVideo && videoUrl
              ? t('MESSAGE_DETAILS.AD.OPEN_VIDEO')
              : t('MESSAGE_DETAILS.AD.OPEN')
            : undefined
        "
        class="relative flex-shrink-0 block w-full overflow-hidden rounded-md sm:w-40 aspect-video sm:aspect-square bg-n-alpha-2"
        data-test-id="message-details-ad-preview"
      >
        <img
          v-if="pictureUrl && !hasMediaError"
          :src="pictureUrl"
          :alt="ad.headline || title"
          class="block object-cover w-full h-full"
          loading="lazy"
          @error="hasMediaError = true"
        />
        <div
          v-else
          class="flex flex-col items-center justify-center w-full h-full gap-1 p-2 text-xs text-center text-n-slate-11"
        >
          <Icon
            :icon="isVideo ? 'i-lucide-video' : 'i-lucide-image-off'"
            class="size-5"
          />
          <span>{{ t('MESSAGE_DETAILS.AD.MEDIA_UNAVAILABLE') }}</span>
        </div>
        <div
          v-if="isVideo && pictureUrl && !hasMediaError"
          class="absolute inset-0 flex items-center justify-center pointer-events-none"
          data-test-id="message-details-ad-play"
        >
          <div
            class="flex items-center justify-center rounded-full size-10 bg-n-alpha-black2"
          >
            <Icon icon="i-lucide-play" class="text-white size-5 ms-0.5" />
          </div>
        </div>
      </component>

      <div class="flex flex-col flex-1 min-w-0 gap-2">
        <div class="flex flex-wrap items-center gap-1.5">
          <span
            class="inline-flex items-center gap-1 px-1.5 py-0.5 text-xs font-medium rounded-md"
            :class="look.chip"
          >
            <Icon :icon="look.icon" class="flex-shrink-0 size-3.5" />
            {{ title }}
          </span>
          <span
            v-if="mediaLabel"
            class="inline-flex items-center gap-1 px-1.5 py-0.5 text-xs rounded-md bg-n-alpha-2 text-n-slate-11"
          >
            <Icon
              :icon="isVideo ? 'i-lucide-video' : 'i-lucide-image'"
              class="flex-shrink-0 size-3.5"
            />
            {{ mediaLabel }}
          </span>
        </div>
        <p
          class="m-0 text-base font-semibold break-words text-n-slate-12"
          :class="{ 'italic font-normal text-n-slate-11': !ad.headline }"
          data-test-id="message-details-ad-headline"
        >
          {{ ad.headline || t('MESSAGE_DETAILS.AD.NO_HEADLINE') }}
        </p>
        <a
          v-if="sourceUrl"
          :href="sourceUrl"
          target="_blank"
          rel="noopener noreferrer"
          class="inline-flex items-center self-start gap-1 text-sm font-medium hover:underline"
          :class="look.accent"
          data-test-id="message-details-ad-open"
        >
          {{
            isPost
              ? t('MESSAGE_DETAILS.AD.OPEN_POST')
              : t('MESSAGE_DETAILS.AD.OPEN')
          }}
          <Icon icon="i-lucide-external-link" class="flex-shrink-0 size-3.5" />
        </a>
      </div>
    </div>

    <div v-if="ad.body" class="flex flex-col gap-1">
      <span class="text-xs text-n-slate-11 sm:text-sm">
        {{ t('MESSAGE_DETAILS.AD.FIELDS.BODY') }}
      </span>
      <p
        class="m-0 text-sm leading-6 break-words whitespace-pre-line text-n-slate-12"
        data-test-id="message-details-ad-body"
      >
        {{ ad.body }}
      </p>
    </div>

    <dl class="flex flex-col gap-2.5 m-0">
      <MessageDetailsRow
        :label="t('MESSAGE_DETAILS.AD.FIELDS.PLATFORM')"
        :value="platformName"
      />
      <MessageDetailsRow
        :label="t('MESSAGE_DETAILS.AD.FIELDS.KIND')"
        :value="kindLabel"
      />
      <MessageDetailsRow
        v-if="mediaLabel"
        :label="t('MESSAGE_DETAILS.AD.FIELDS.MEDIA_TYPE')"
        :value="mediaLabel"
      />
      <template v-if="!isPost">
        <MessageDetailsRow
          :label="t('MESSAGE_DETAILS.AD.FIELDS.CAMPAIGN')"
          :value="ad.campaign_name || ad.campaign_id"
          :hint="ad.campaign_name ? idHint(ad.campaign_id) : ''"
          data-test-id="message-details-ad-campaign"
        />
        <MessageDetailsRow
          :label="t('MESSAGE_DETAILS.AD.FIELDS.ADSET')"
          :value="ad.adset_name || ad.adset_id"
          :hint="ad.adset_name ? idHint(ad.adset_id) : ''"
          data-test-id="message-details-ad-adset"
        />
        <MessageDetailsRow
          v-if="ad.ad_name"
          :label="t('MESSAGE_DETAILS.AD.FIELDS.AD_NAME')"
          :value="ad.ad_name"
        />
      </template>
      <MessageDetailsRow
        v-if="ad.source_id"
        :label="t('MESSAGE_DETAILS.AD.FIELDS.AD_ID')"
        :value="ad.source_id"
        copy
        test-id="message-details-ad-id"
        copy-test-id="copy-ad-id"
      />
      <MessageDetailsRow
        v-if="ad.ctwa_clid"
        :label="t('MESSAGE_DETAILS.AD.FIELDS.CLICK_ID')"
        :value="ad.ctwa_clid"
        copy
        test-id="message-details-ad-clid"
        copy-test-id="copy-ad-clid"
      />
      <MessageDetailsRow
        v-if="sourceUrl"
        :label="t('MESSAGE_DETAILS.AD.FIELDS.URL')"
      >
        <a
          :href="sourceUrl"
          target="_blank"
          rel="noopener noreferrer"
          class="inline-flex items-start min-w-0 gap-1 text-sm leading-5 hover:underline text-n-blue-11"
          data-test-id="message-details-ad-url"
        >
          <span class="min-w-0 [overflow-wrap:anywhere]">{{ sourceUrl }}</span>
          <Icon
            icon="i-lucide-external-link"
            class="flex-shrink-0 size-3.5 mt-0.5"
          />
        </a>
      </MessageDetailsRow>
    </dl>

    <p
      v-if="!isPost && !hasCampaign && ad.platform !== 'google'"
      class="m-0 text-xs text-n-slate-10"
      data-test-id="message-details-ad-no-campaign"
    >
      {{ t('MESSAGE_DETAILS.AD.NO_CAMPAIGN_HINT') }}
    </p>
  </div>
</template>
