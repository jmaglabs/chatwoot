<script setup>
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { getFileInfo } from '@chatwoot/utils';
import FileIcon from 'next/icon/FileIcon.vue';
import { isHttpLink } from './templateHelper';

// What tells a WhatsApp template apart: the badge with its name, and its title
// (text, image, video, document or location).
const props = defineProps({
  preview: { type: Object, required: true },
});
const { t } = useI18n();

const header = computed(() => props.preview.header ?? {});
const url = computed(() =>
  isHttpLink(header.value.url) ? header.value.url : null
);
const mediaFailed = ref(false);
// A copy can ask its media to wait: it is then loaded only after a click.
const mediaAsked = ref(false);
const waitsForClick = computed(
  () => header.value.load === 'click' && !mediaAsked.value
);
const showsMedia = type =>
  header.value.type === type &&
  !!url.value &&
  !mediaFailed.value &&
  !waitsForClick.value;

const typeLabel = computed(
  () =>
    ({
      image: t('WHATSAPP_TEMPLATES.MESSAGE.IMAGE'),
      video: t('WHATSAPP_TEMPLATES.MESSAGE.VIDEO'),
      document: t('WHATSAPP_TEMPLATES.MESSAGE.DOCUMENT'),
    })[header.value.type]
);
const file = computed(() => {
  const info = getFileInfo(header.value.name || url.value || '');
  return { name: header.value.name || info.name, type: info.type };
});
const showLabel = computed(() => {
  if (!url.value || !waitsForClick.value) return undefined;
  return {
    image: t('WHATSAPP_TEMPLATES.MESSAGE.SHOW_IMAGE'),
    video: t('WHATSAPP_TEMPLATES.MESSAGE.SHOW_VIDEO'),
  }[header.value.type];
});

const place = computed(() => {
  const { latitude, longitude, name, address } = header.value;
  const lat = Number.parseFloat(latitude);
  const long = Number.parseFloat(longitude);
  return {
    name: name || t('WHATSAPP_TEMPLATES.MESSAGE.LOCATION'),
    address,
    mapUrl:
      Number.isFinite(lat) && Number.isFinite(long)
        ? `https://maps.google.com/?q=${lat},${long}`
        : null,
  };
});

const cardClass =
  'flex items-center min-w-0 gap-2 p-2 rounded-lg bg-n-alpha-2 text-n-slate-12';
const roundLinkClass =
  'grid rounded-full size-8 shrink-0 place-content-center bg-n-solid-1 text-n-slate-11 hover:text-n-slate-12 outline outline-1 outline-offset-[-1px] outline-n-weak transition-colors';
</script>

<template>
  <div class="flex flex-col min-w-0 gap-3">
    <span
      class="self-start inline-flex items-center gap-1 max-w-full px-2 py-1 rounded-xl text-xxs leading-4 font-semibold uppercase tracking-wide bg-n-alpha-2 text-n-slate-11"
      data-template-badge
    >
      <span class="i-lucide-file-text size-3 shrink-0" />
      <span class="min-w-0 [overflow-wrap:anywhere]">
        {{ t('WHATSAPP_TEMPLATES.MESSAGE.BADGE', { name: preview.name }) }}
      </span>
    </span>

    <p
      v-if="header.type === 'text'"
      class="mb-0 text-base font-semibold [overflow-wrap:anywhere]"
      data-template-title
    >
      {{ header.text }}
    </p>

    <a
      v-else-if="showsMedia('image')"
      :href="url"
      target="_blank"
      rel="noopener noreferrer"
      data-template-image
    >
      <img
        :src="url"
        :alt="file.name || typeLabel"
        class="w-full rounded-lg max-h-72 object-cover"
        @error="mediaFailed = true"
      />
    </a>

    <video
      v-else-if="showsMedia('video')"
      :src="url"
      controls
      preload="metadata"
      class="w-full rounded-lg max-h-72 bg-n-alpha-2"
      data-template-video
      @error="mediaFailed = true"
    />

    <div
      v-else-if="typeLabel"
      :class="[cardClass, { 'flex-wrap': showLabel }]"
      data-template-file
    >
      <span
        class="grid text-xl rounded-lg size-9 shrink-0 place-content-center bg-n-solid-1"
      >
        <span
          v-if="header.type === 'image'"
          class="i-lucide-image size-5 text-n-slate-11"
        />
        <span
          v-else-if="header.type === 'video'"
          class="i-lucide-video size-5 text-n-slate-11"
        />
        <FileIcon v-else :file-type="file.type || 'pdf'" />
      </span>
      <span class="flex flex-col flex-1 min-w-0">
        <span
          class="font-semibold line-clamp-3 [overflow-wrap:anywhere]"
          :title="file.name"
        >
          {{ file.name || typeLabel }}
        </span>
        <span class="text-xs uppercase text-n-slate-11">
          {{ file.type || typeLabel }}
        </span>
      </span>
      <a
        v-if="url"
        :href="url"
        target="_blank"
        rel="noopener noreferrer"
        :class="roundLinkClass"
        :title="t('CONVERSATION.DOWNLOAD')"
        :aria-label="t('CONVERSATION.DOWNLOAD')"
        data-template-download
      >
        <span class="i-lucide-download size-4" />
      </a>
      <button
        v-if="showLabel"
        type="button"
        class="w-full px-2 py-1.5 text-xs font-medium text-center break-words transition-colors rounded-md bg-n-solid-1 text-n-slate-12 outline outline-1 outline-offset-[-1px] outline-n-weak hover:bg-n-alpha-2"
        :title="t('WHATSAPP_TEMPLATES.MESSAGE.SHOW_MEDIA_HINT')"
        data-template-show
        @click="mediaAsked = true"
      >
        {{ showLabel }}
      </button>
    </div>

    <div
      v-else-if="header.type === 'location'"
      :class="cardClass"
      data-template-location
    >
      <span
        class="grid rounded-lg size-9 shrink-0 place-content-center bg-n-solid-1 text-n-slate-11"
      >
        <span class="i-lucide-map-pin size-5" />
      </span>
      <span class="flex flex-col flex-1 min-w-0">
        <span class="font-semibold [overflow-wrap:anywhere]">
          {{ place.name }}
        </span>
        <span
          v-if="place.address"
          class="text-xs text-n-slate-11 [overflow-wrap:anywhere]"
        >
          {{ place.address }}
        </span>
      </span>
      <a
        v-if="place.mapUrl"
        :href="place.mapUrl"
        target="_blank"
        rel="noopener noreferrer"
        :class="roundLinkClass"
        :title="t('COMPONENTS.LOCATION_BUBBLE.SEE_ON_MAP')"
        :aria-label="t('COMPONENTS.LOCATION_BUBBLE.SEE_ON_MAP')"
      >
        <span class="i-lucide-external-link size-4" />
      </a>
    </div>
  </div>
</template>
