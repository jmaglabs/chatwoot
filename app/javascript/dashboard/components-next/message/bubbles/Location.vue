<script setup>
import { computed, ref } from 'vue';
import BaseAttachmentBubble from './BaseAttachment.vue';
import LocationMap from './LocationMap.vue';
import { useI18n } from 'vue-i18n';
import { useMessageContext } from '../provider.js';

const { attachments } = useMessageContext();
const { t } = useI18n();

const attachment = computed(() => {
  return attachments.value[0];
});

const lat = computed(() => {
  return attachment.value.coordinatesLat;
});
const long = computed(() => {
  return attachment.value.coordinatesLong;
});

// 5 decimal places are about 1 m: enough to read, without the long tail.
const shortCoordinate = value =>
  Number.isFinite(Number(value)) ? Number(Number(value).toFixed(5)) : value;

const coordinates = computed(
  () => `${shortCoordinate(lat.value)}, ${shortCoordinate(long.value)}`
);

// Name and address come apart when the location was sent from the reply box;
// a channel sends them joined in the fallback title.
const name = computed(() => attachment.value.meta?.name || '');
const address = computed(() => attachment.value.meta?.address || '');
const fallbackTitle = computed(
  () => attachment.value.fallbackTitle || attachment.value.fallback_title || ''
);

const heading = computed(
  () => name.value || address.value || fallbackTitle.value
);
const subheading = computed(() => (name.value ? address.value : ''));

const mapUrl = computed(
  () => `https://maps.google.com/?q=${lat.value},${long.value}`
);

const mapFailed = ref(false);
// 0,0 is the default of an attachment without coordinates; the tiles of
// Web Mercator stop at about 85° of latitude.
const showMap = computed(() => {
  const latitude = Number(lat.value);
  const longitude = Number(long.value);
  if (mapFailed.value) return false;
  if (!Number.isFinite(latitude) || !Number.isFinite(longitude)) return false;
  if (latitude === 0 && longitude === 0) return false;
  return Math.abs(latitude) <= 85 && Math.abs(longitude) <= 180;
});
</script>

<template>
  <BaseAttachmentBubble
    icon="i-ph-navigation-arrow-fill"
    icon-bg-color="bg-[#0D9B8A]"
    sender-translation-key="CONVERSATION.SHARED_ATTACHMENT.LOCATION"
    :content="heading || coordinates"
    :action="{
      label: t('COMPONENTS.LOCATION_BUBBLE.SEE_ON_MAP'),
      href: mapUrl,
    }"
  >
    <template v-if="showMap" #media>
      <LocationMap
        :lat="Number(lat)"
        :long="Number(long)"
        :href="mapUrl"
        :label="t('COMPONENTS.LOCATION_BUBBLE.SEE_ON_MAP')"
        @failed="mapFailed = true"
      />
    </template>
    <div
      v-if="heading"
      class="line-clamp-2 break-words text-sm text-n-slate-12"
      data-test-id="location-heading"
    >
      {{ heading }}
    </div>
    <div
      v-if="subheading"
      class="line-clamp-2 break-words text-sm text-n-slate-11"
      data-test-id="location-address"
    >
      {{ subheading }}
    </div>
    <div
      class="truncate tabular-nums"
      :class="heading ? 'text-xs text-n-slate-10' : 'text-sm text-n-slate-11'"
      data-test-id="location-coordinates"
    >
      {{ coordinates }}
    </div>
  </BaseAttachmentBubble>
</template>
