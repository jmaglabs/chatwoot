<script setup>
// About how a post will look on each network.
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import Button from 'dashboard/components-next/button/Button.vue';
import ListingTabs from 'dashboard/components-next/listing/ListingTabs.vue';
import AdPicture from '../../crm/ads/AdPicture.vue';
import GooglePostFacts from './GooglePostFacts.vue';
import { shownOnGoogle } from '../googlePost';
import { NETWORK_ICONS } from '../networks';

const props = defineProps({
  connections: { type: Array, required: true }, // the chosen ones
  files: { type: Array, required: true },
  caption: { type: String, required: true },
  link: { type: String, required: true },
  imageFormat: { type: String, required: true },
  googlePost: { type: Object, default: null },
});

const { t } = useI18n();

const RATIOS = { square: 1, portrait: 0.8 };
// What Instagram takes, from the tallest to the widest. A video alone is a reel.
const TALLEST = 0.8;
const TALLEST_REEL = 9 / 16;
const WIDEST = 1.91;
const GOOGLE_RATIO = 4 / 3;

const connectionId = ref('');
const connection = computed(
  () =>
    props.connections.find(({ id }) => String(id) === connectionId.value) ||
    props.connections[0]
);
// The same store may have one name on Instagram and on Google.
const tabs = computed(() =>
  props.connections.map(({ id, name, label }) => ({
    value: String(id),
    label:
      props.connections.filter(item => item.name === name).length > 1
        ? label
        : name,
  }))
);
const activeTab = computed({
  get: () => String(connection.value.id),
  set: value => {
    connectionId.value = value;
  },
});

const index = ref(0);
const isGoogle = computed(() => connection.value?.network === 'google');
const facts = computed(
  () => isGoogle.value && shownOnGoogle(props.googlePost, props.link)
);
// Google takes one photo, the first.
const shownFiles = computed(() =>
  isGoogle.value
    ? props.files.filter(({ kind }) => kind === 'image').slice(0, 1)
    : props.files
);
const file = computed(() => shownFiles.value[index.value]);
watch(
  () => shownFiles.value.length,
  length => {
    index.value = Math.max(Math.min(index.value, length - 1), 0);
  }
);

// The first one gives the shape of all.
const ratio = computed(() => {
  const [{ kind, width, height }] = shownFiles.value;
  const isReel = kind === 'video' && props.files.length === 1;
  if (kind === 'image' && RATIOS[props.imageFormat])
    return RATIOS[props.imageFormat];
  if (isGoogle.value) return GOOGLE_RATIO;
  const natural = width && height ? width / height : 1;
  if (connection.value.network === 'facebook' && !isReel) return natural;
  return Math.min(Math.max(natural, isReel ? TALLEST_REEL : TALLEST), WIDEST);
});
</script>

<template>
  <section
    class="flex flex-col min-w-0 gap-3"
    :aria-label="t('SOCIAL_MEDIA.COMPOSE.PREVIEW.TITLE')"
    data-testid="post-preview"
  >
    <h2 class="mb-0 text-sm font-medium text-n-slate-12">
      {{ t('SOCIAL_MEDIA.COMPOSE.PREVIEW.TITLE') }}
    </h2>
    <p v-if="!connection" class="mb-0 text-sm text-n-slate-11">
      {{ t('SOCIAL_MEDIA.COMPOSE.PREVIEW.NO_NETWORK') }}
    </p>
    <template v-else>
      <ListingTabs
        v-if="tabs.length > 1"
        v-model="activeTab"
        :tabs="tabs"
        :label="t('SOCIAL_MEDIA.COMPOSE.PREVIEW.NETWORK')"
        class="flex-wrap !mx-0 [&>button]:h-auto [&>button]:min-h-8 [&>button]:max-w-full [&>button]:py-1 [&>button]:text-start [&>button]:[overflow-wrap:anywhere]"
      />
      <div
        class="flex flex-col overflow-hidden border rounded-xl border-n-weak bg-n-solid-1"
      >
        <div class="flex items-center gap-2 p-3 text-sm text-n-slate-12">
          <span
            :class="NETWORK_ICONS[connection.network]"
            class="size-5 shrink-0"
          />
          <span class="min-w-0 font-medium [overflow-wrap:anywhere]">
            {{ connection.username || connection.account || connection.name }}
          </span>
        </div>
        <!-- Instagram has the caption below the photo, and Facebook above. -->
        <p
          v-if="caption && !isGoogle"
          class="px-3 pb-3 mb-0 overflow-y-auto text-sm break-words whitespace-pre-line text-n-slate-12 max-h-48"
          :class="{ 'order-last pt-3': connection.network === 'instagram' }"
        >
          {{ caption }}
        </p>
        <div v-if="file" class="relative">
          <video
            v-if="file.kind === 'video'"
            :key="file.id"
            :src="file.url"
            controls
            playsinline
            preload="metadata"
            class="block object-contain w-full bg-n-alpha-2"
            :style="{ aspectRatio: ratio }"
          />
          <AdPicture
            v-else
            :src="file.url"
            class="w-full"
            :style="{ aspectRatio: ratio }"
          />
          <template v-if="shownFiles.length > 1">
            <span
              class="absolute px-2 py-0.5 text-xs text-white rounded-full top-2 end-2 bg-n-black/70 tabular-nums"
            >
              {{
                t('SOCIAL_MEDIA.COMPOSE.PREVIEW.POSITION', {
                  position: index + 1,
                  total: shownFiles.length,
                })
              }}
            </span>
            <Button
              v-if="index"
              type="button"
              size="xs"
              color="slate"
              icon="i-lucide-chevron-left"
              class="absolute top-1/2 start-2 rtl:rotate-180"
              :aria-label="t('SOCIAL_MEDIA.COMPOSE.PREVIEW.PREVIOUS')"
              data-testid="preview-previous"
              @click="index -= 1"
            />
            <Button
              v-if="index < shownFiles.length - 1"
              type="button"
              size="xs"
              color="slate"
              icon="i-lucide-chevron-right"
              class="absolute top-1/2 end-2 rtl:rotate-180"
              :aria-label="t('SOCIAL_MEDIA.COMPOSE.PREVIEW.NEXT')"
              data-testid="preview-next"
              @click="index += 1"
            />
          </template>
        </div>
        <GooglePostFacts
          v-if="isGoogle && (caption || facts.title || facts.action)"
          :post="facts"
          class="p-3"
        >
          <p
            v-if="caption"
            class="mb-0 overflow-y-auto break-words whitespace-pre-line max-h-48"
          >
            {{ caption }}
          </p>
        </GooglePostFacts>
        <p
          v-else-if="link"
          class="p-3 mb-0 text-sm bg-n-alpha-2 text-n-blue-11 [overflow-wrap:anywhere]"
        >
          {{ link }}
        </p>
        <p
          v-if="!file && !caption && !link && !facts.title"
          class="px-3 pt-6 pb-10 mb-0 text-sm text-center text-n-slate-11"
        >
          {{ t('SOCIAL_MEDIA.COMPOSE.PREVIEW.EMPTY') }}
        </p>
      </div>
      <p class="mb-0 text-xs text-n-slate-11">
        {{ t('SOCIAL_MEDIA.COMPOSE.PREVIEW.HINT') }}
      </p>
    </template>
  </section>
</template>
