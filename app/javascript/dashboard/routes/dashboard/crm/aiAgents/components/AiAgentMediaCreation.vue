<script setup>
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAccount } from 'dashboard/composables/useAccount';
import { useAdmin } from 'dashboard/composables/useAdmin';
import { localeTag, providerReady } from '../../../settings/crmAi/helpers';
import { MEDIA_MODES, createsImages, createsVideos } from '../helpers';
import { loadOpenrouterMediaModels } from '../openrouterModels';

// Imagens e vídeos: whether this agent creates an image or a video when the
// customer asks, and with which OpenRouter model. Off by default. A missing key
// never blocks saving: the agent answers in text until the key is there.
const props = defineProps({
  // Providers of the CRM AI settings endpoint, or null while they load.
  providers: { type: Array, default: null },
  fieldClass: { type: String, default: '' },
});
const form = defineModel({ type: Object, required: true });

const { t, locale } = useI18n();
const { accountScopedRoute } = useAccount();
// The keys stay with administrators: the other roles see the warning without the link.
const { isAdmin } = useAdmin();
const keysRoute = {
  ...accountScopedRoute('settings_applications'),
  hash: '#ai',
};

const MODE_TEXTS = {
  off: () => t('CRM_AI_AGENTS.MEDIA_CREATION.MODES.OFF'),
  images: () => t('CRM_AI_AGENTS.MEDIA_CREATION.MODES.IMAGES'),
  images_and_videos: () =>
    t('CRM_AI_AGENTS.MEDIA_CREATION.MODES.IMAGES_AND_VIDEOS'),
};

const mode = computed(() => form.value.media_creation || 'off');
const wantsImages = computed(() => createsImages(mode.value));
const wantsVideos = computed(() => createsVideos(mode.value));

const keyMissing = computed(() => {
  if (mode.value === 'off' || !props.providers) return false;
  const openrouter = props.providers.find(item => item.id === 'openrouter');
  return !providerReady(openrouter);
});

// Public lists of OpenRouter (no key, no cost), read once per page.
const models = ref({ image: [], video: [] });
const states = ref({ image: 'idle', video: 'idle' });
const load = async kind => {
  if (['loading', 'done'].includes(states.value[kind])) return;
  states.value = { ...states.value, [kind]: 'loading' };
  try {
    const list = await loadOpenrouterMediaModels(kind);
    models.value = { ...models.value, [kind]: list };
    states.value = { ...states.value, [kind]: list.length ? 'done' : 'error' };
  } catch (error) {
    states.value = { ...states.value, [kind]: 'error' };
  }
};
const retry = kind => {
  states.value = { ...states.value, [kind]: 'idle' };
  load(kind);
};
watch(
  [wantsImages, wantsVideos],
  ([images, videos]) => {
    if (images) load('image');
    if (videos) load('video');
  },
  { immediate: true }
);

// A saved model that left the list stays visible, marked, so nothing changes
// without the person seeing it.
const savedMissing = (kind, field) =>
  Boolean(form.value[field]) &&
  states.value[kind] === 'done' &&
  !models.value[kind].some(item => item.id === form.value[field]);

const money = value =>
  new Intl.NumberFormat(localeTag(locale.value), {
    minimumFractionDigits: 2,
    maximumFractionDigits: 3,
  }).format(value);
const videoLabel = model =>
  Number.isFinite(model.price_per_second)
    ? t('CRM_AI_AGENTS.MEDIA_CREATION.VIDEO_PRICE', {
        name: model.name || model.id,
        price: money(model.price_per_second),
      })
    : model.name || model.id;

// The shortest video of the chosen model, the one the agent asks for.
const chosenVideo = computed(() =>
  models.value.video.find(item => item.id === form.value.video_model)
);
const videoCost = computed(() => {
  const model = chosenVideo.value;
  const seconds = Math.min(...(model?.durations || []));
  if (!model || !Number.isFinite(seconds)) return '';
  if (!Number.isFinite(model.price_per_second)) return '';
  const cost = money(model.price_per_second * seconds);
  const top = model.max_price_per_second;
  if (Number.isFinite(top) && top > model.price_per_second) {
    return t('CRM_AI_AGENTS.MEDIA_CREATION.VIDEO_COST_RANGE', {
      seconds,
      cost,
      max: money(top * seconds),
    });
  }
  return t('CRM_AI_AGENTS.MEDIA_CREATION.VIDEO_COST', { seconds, cost });
});

// A closed select cuts a long name on a phone: the chosen model is repeated
// below it in full.
const chosenText = (kind, field) => {
  const model = models.value[kind].find(item => item.id === form.value[field]);
  if (!model) return '';
  return kind === 'video' ? videoLabel(model) : model.name || model.id;
};

const PICKERS = computed(() =>
  [
    wantsImages.value && {
      kind: 'image',
      field: 'image_model',
      label: t('CRM_AI_AGENTS.MEDIA_CREATION.IMAGE_MODEL'),
    },
    wantsVideos.value && {
      kind: 'video',
      field: 'video_model',
      label: t('CRM_AI_AGENTS.MEDIA_CREATION.VIDEO_MODEL'),
    },
  ].filter(Boolean)
);
</script>

<template>
  <section
    class="flex flex-col gap-2 min-w-0"
    data-testid="ai-agent-media-creation"
  >
    <h2 class="mb-0 text-sm font-medium text-n-slate-12">
      {{ t('CRM_AI_AGENTS.MEDIA_CREATION.TITLE') }}
    </h2>
    <p class="mb-0 text-xs break-words text-n-slate-11">
      {{ t('CRM_AI_AGENTS.MEDIA_CREATION.HELP') }}
    </p>
    <ul
      role="radiogroup"
      :aria-label="t('CRM_AI_AGENTS.MEDIA_CREATION.TITLE')"
      class="flex flex-col m-0 list-none border divide-y rounded-xl border-n-weak divide-n-weak"
    >
      <li v-for="item in MEDIA_MODES" :key="item">
        <label
          :data-testid="`ai-agent-media-creation-${item}`"
          class="flex items-start gap-3 px-3 py-2 text-sm cursor-pointer text-n-slate-12"
        >
          <input
            v-model="form.media_creation"
            type="radio"
            name="ai-agent-media-creation"
            :value="item"
            class="mt-0.5 shrink-0"
          />
          <span class="min-w-0 break-words">{{ MODE_TEXTS[item]() }}</span>
        </label>
      </li>
    </ul>

    <div
      v-if="keyMissing"
      role="status"
      data-testid="ai-agent-media-creation-no-key"
      class="flex flex-col items-start gap-2 px-4 py-3 text-sm rounded-xl bg-n-amber-3 text-n-amber-12"
    >
      <p class="mb-0 break-words">
        {{ t('CRM_AI_AGENTS.MEDIA_CREATION.NO_KEY') }}
      </p>
      <router-link
        v-if="isAdmin"
        data-testid="ai-agent-media-creation-link"
        :to="keysRoute"
        class="font-medium underline text-n-amber-12"
      >
        {{ t('CRM_AI_AGENTS.MEDIA_CREATION.LINK') }}
      </router-link>
    </div>

    <div
      v-for="picker in PICKERS"
      :key="picker.kind"
      class="flex flex-col min-w-0 gap-1"
    >
      <label class="flex flex-col min-w-0 gap-1 text-sm text-n-slate-12">
        {{ picker.label }}
        <select
          v-model="form[picker.field]"
          :data-testid="`ai-agent-${picker.kind}-model`"
          class="ltr:pr-6 rtl:pl-6"
          :class="fieldClass"
          :disabled="states[picker.kind] === 'loading'"
        >
          <option value="" disabled>
            {{ t('CRM_AI_AGENTS.MEDIA_CREATION.CHOOSE_MODEL') }}
          </option>
          <option
            v-if="savedMissing(picker.kind, picker.field)"
            :value="form[picker.field]"
          >
            {{
              t('CRM_AI_AGENTS.MEDIA_CREATION.SAVED_MODEL', {
                model: form[picker.field],
              })
            }}
          </option>
          <option
            v-for="model in models[picker.kind]"
            :key="model.id"
            :value="model.id"
          >
            {{
              picker.kind === 'video'
                ? videoLabel(model)
                : model.name || model.id
            }}
          </option>
        </select>
      </label>
      <p
        v-if="chosenText(picker.kind, picker.field)"
        :data-testid="`ai-agent-${picker.kind}-model-chosen`"
        class="mb-0 text-xs break-words text-n-slate-11"
      >
        {{ chosenText(picker.kind, picker.field) }}
      </p>
      <p
        v-if="states[picker.kind] === 'loading'"
        role="status"
        :data-testid="`ai-agent-${picker.kind}-model-loading`"
        class="mb-0 text-xs text-n-slate-11"
      >
        {{ t('CRM_AI_AGENTS.MEDIA_CREATION.LOADING') }}
      </p>
      <div
        v-else-if="states[picker.kind] === 'error'"
        role="status"
        :data-testid="`ai-agent-${picker.kind}-model-error`"
        class="flex flex-wrap items-center gap-2 text-xs text-n-ruby-11"
      >
        <span class="break-words">
          {{ t('CRM_AI_AGENTS.MEDIA_CREATION.LOAD_ERROR') }}
        </span>
        <button
          type="button"
          class="font-medium underline"
          :data-testid="`ai-agent-${picker.kind}-model-retry`"
          @click="retry(picker.kind)"
        >
          {{ t('CRM_AI_AGENTS.MEDIA_CREATION.RETRY') }}
        </button>
      </div>
      <p
        v-if="!form[picker.field]"
        :data-testid="`ai-agent-${picker.kind}-model-required`"
        class="mb-0 text-xs break-words text-n-ruby-11"
      >
        {{ t('CRM_AI_AGENTS.MEDIA_CREATION.MODEL_REQUIRED') }}
      </p>
      <p
        v-if="picker.kind === 'image'"
        class="mb-0 text-xs break-words text-n-slate-11"
      >
        {{ t('CRM_AI_AGENTS.MEDIA_CREATION.IMAGE_COST') }}
      </p>
      <template v-else>
        <p
          v-if="videoCost"
          data-testid="ai-agent-video-cost"
          class="mb-0 text-xs break-words text-n-slate-11"
        >
          {{ videoCost }}
        </p>
        <p
          role="note"
          data-testid="ai-agent-video-warning"
          class="px-3 py-2 mb-0 text-sm break-words rounded-lg bg-n-amber-3 text-n-amber-12"
        >
          {{ t('CRM_AI_AGENTS.MEDIA_CREATION.VIDEO_WARNING') }}
        </p>
      </template>
    </div>

    <p
      v-if="mode !== 'off'"
      data-testid="ai-agent-media-creation-limits"
      class="mb-0 text-xs break-words text-n-slate-11"
    >
      {{ t('CRM_AI_AGENTS.MEDIA_CREATION.LIMITS') }}
    </p>
  </section>
</template>
