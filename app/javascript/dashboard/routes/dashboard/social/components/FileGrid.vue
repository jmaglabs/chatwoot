<script setup>
import { useI18n } from 'vue-i18n';
import MediaPreview from './MediaPreview.vue';
import { formatDuration } from '../media';

defineProps({
  files: { type: Array, required: true },
  // To choose some of them: the ids of the chosen ones, in order.
  chosenIds: { type: Array, default: null },
});
const emit = defineEmits(['open']);

const { t } = useI18n();
</script>

<template>
  <ul
    class="grid grid-cols-2 gap-3 p-0 m-0 list-none sm:grid-cols-3 lg:grid-cols-4"
  >
    <li v-for="file in files" :key="file.id" class="min-w-0">
      <button
        type="button"
        class="flex flex-col w-full gap-1.5 p-1.5 rounded-xl text-start hover:bg-n-alpha-1"
        :aria-label="
          chosenIds
            ? file.name
            : t('SOCIAL_MEDIA.LIBRARY.OPEN_FILE', { name: file.name })
        "
        :aria-pressed="chosenIds ? chosenIds.includes(file.id) : undefined"
        data-testid="social-file"
        @click="emit('open', file)"
      >
        <span
          class="relative block w-full overflow-hidden rounded-lg"
          :class="{
            'ring-2 ring-n-brand': chosenIds?.includes(file.id),
          }"
        >
          <MediaPreview :file="file" class="w-full aspect-square" />
          <span
            v-if="file.kind === 'video'"
            class="absolute flex items-center gap-1 px-1.5 py-0.5 text-xs text-white rounded-md bottom-1.5 end-1.5 bg-n-black/70 tabular-nums"
          >
            <span class="i-lucide-play size-3" />
            {{ file.duration_ms ? formatDuration(file.duration_ms) : '' }}
          </span>
          <span
            v-if="chosenIds?.includes(file.id)"
            class="absolute flex items-center justify-center text-xs font-medium text-white rounded-full size-6 top-1.5 end-1.5 bg-n-brand tabular-nums"
          >
            {{ chosenIds.indexOf(file.id) + 1 }}
          </span>
        </span>
        <span
          class="w-full text-sm text-n-slate-12 line-clamp-2 [overflow-wrap:anywhere]"
        >
          {{ file.name }}
        </span>
      </button>
    </li>
  </ul>
</template>
