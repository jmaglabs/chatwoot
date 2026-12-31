<script setup>
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import Checkbox from 'dashboard/components-next/checkbox/Checkbox.vue';
import { resolvedChoice } from '../../../settings/crmAi/helpers';
import { refusedMedia } from '../helpers';
import { loadOpenrouterModels } from '../openrouterModels';

// What an AI agent reads besides text. A provider or model that does not take
// it is no reason to refuse: the customer goes to a person, and the screen says so.
const props = defineProps({
  // Providers of the CRM AI settings endpoint, or null while they load.
  providers: { type: Array, default: null },
});
const form = defineModel({ type: Object, required: true });

const { t } = useI18n();

const OPTIONS = {
  hear_audio: {
    label: () => t('CRM_AI_AGENTS.MEDIA.HEAR_AUDIO'),
    help: () => t('CRM_AI_AGENTS.MEDIA.HEAR_AUDIO_HELP'),
    refused: () => t('CRM_AI_AGENTS.MEDIA.AUDIO_REFUSED'),
  },
  see_images: {
    label: () => t('CRM_AI_AGENTS.MEDIA.SEE_IMAGES'),
    help: () => t('CRM_AI_AGENTS.MEDIA.SEE_IMAGES_HELP'),
    refused: () => t('CRM_AI_AGENTS.MEDIA.PHOTO_REFUSED'),
  },
  read_pdfs: {
    label: () => t('CRM_AI_AGENTS.MEDIA.READ_PDFS'),
    help: () => t('CRM_AI_AGENTS.MEDIA.READ_PDFS_HELP'),
  },
  see_videos: {
    label: () => t('CRM_AI_AGENTS.MEDIA.SEE_VIDEOS'),
    help: () => t('CRM_AI_AGENTS.MEDIA.SEE_VIDEOS_HELP'),
    refused: () => t('CRM_AI_AGENTS.MEDIA.VIDEO_REFUSED'),
  },
};
// The OpenRouter list says which model reads photos. Read once per page.
const catalogModels = ref([]);
const catalogProvider = computed(() =>
  (props.providers || []).find(
    item =>
      item.catalog &&
      item.id === resolvedChoice(form.value, props.providers).provider
  )
);
watch(
  catalogProvider,
  provider => {
    if (!provider || catalogModels.value.length) return;
    loadOpenrouterModels()
      .then(models => {
        catalogModels.value = models;
      })
      .catch(() => {});
  },
  { immediate: true }
);

const refused = computed(() =>
  refusedMedia(form.value, props.providers, catalogModels.value)
);
</script>

<template>
  <section class="flex flex-col gap-2">
    <h2 class="mb-0 text-sm font-medium text-n-slate-12">
      {{ t('CRM_AI_AGENTS.MEDIA.TITLE') }}
    </h2>
    <p class="mb-0 text-xs text-n-slate-11">
      {{ t('CRM_AI_AGENTS.MEDIA.HELP') }}
    </p>
    <ul
      class="flex flex-col m-0 list-none border divide-y rounded-xl border-n-weak divide-n-weak"
    >
      <li v-for="(option, field) in OPTIONS" :key="field">
        <label
          :data-testid="`ai-agent-${field}`"
          class="flex items-start gap-3 px-3 py-2 text-sm cursor-pointer text-n-slate-12"
        >
          <Checkbox
            class="mt-0.5 shrink-0"
            :model-value="form[field]"
            @update:model-value="checked => (form[field] = checked)"
          />
          <span class="flex flex-col min-w-0">
            <span>{{ option.label() }}</span>
            <span class="text-xs text-n-slate-11">{{ option.help() }}</span>
          </span>
        </label>
        <div v-if="refused.includes(field)" class="px-3 pb-3">
          <p
            role="status"
            :data-testid="`ai-agent-${field}-refused`"
            class="px-3 py-2 mb-0 text-sm break-words rounded-lg bg-n-amber-3 text-n-amber-12"
          >
            {{ option.refused() }}
          </p>
        </div>
      </li>
    </ul>
  </section>
</template>
