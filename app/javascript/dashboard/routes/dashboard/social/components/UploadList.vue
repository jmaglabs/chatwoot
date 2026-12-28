<script setup>
// The files being sent, and those that were not accepted.
import { useI18n } from 'vue-i18n';
import Button from 'dashboard/components-next/button/Button.vue';

defineProps({
  uploads: { type: Array, required: true }, // { id, name, percent, error }
});
const emit = defineEmits(['dismiss']);

const { t } = useI18n();
</script>

<template>
  <section
    class="flex flex-col gap-3 p-4 border rounded-xl border-n-weak"
    data-testid="uploads"
  >
    <h2 class="mb-0 text-sm font-medium text-n-slate-12">
      {{ t('SOCIAL_MEDIA.LIBRARY.UPLOADS.TITLE') }}
    </h2>
    <ul class="flex flex-col gap-3 p-0 m-0 list-none">
      <li
        v-for="{ id, name, percent, error } in uploads"
        :key="id"
        class="flex items-start gap-3 text-sm"
      >
        <div class="flex flex-col flex-1 min-w-0 gap-1">
          <span class="text-n-slate-12 [overflow-wrap:anywhere]">
            {{ name }}
          </span>
          <span v-if="error" role="alert" class="text-n-ruby-11">
            {{ error }}
          </span>
          <progress
            v-else-if="percent !== undefined"
            :value="percent"
            max="100"
            class="w-full h-1.5 overflow-hidden rounded-full appearance-none [&::-webkit-progress-bar]:bg-n-alpha-2 [&::-webkit-progress-value]:bg-n-brand [&::-moz-progress-bar]:bg-n-brand bg-n-alpha-2"
            :aria-label="t('SOCIAL_MEDIA.LIBRARY.UPLOADS.SENDING', { name })"
          />
        </div>
        <Button
          v-if="error"
          type="button"
          icon="i-lucide-x"
          size="xs"
          color="slate"
          variant="ghost"
          :aria-label="t('SOCIAL_MEDIA.LIBRARY.UPLOADS.DISMISS', { name })"
          @click="emit('dismiss', id)"
        />
        <span v-else class="text-xs text-n-slate-11 tabular-nums">
          {{
            percent === undefined
              ? t('SOCIAL_MEDIA.LIBRARY.UPLOADS.WAITING')
              : t('SOCIAL_MEDIA.LIBRARY.UPLOADS.PROGRESS', { percent })
          }}
        </span>
      </li>
    </ul>
  </section>
</template>
