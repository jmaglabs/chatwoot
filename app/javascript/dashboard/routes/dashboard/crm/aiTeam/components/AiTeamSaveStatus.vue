<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';

// Over the Salvar of a dialog with tabs, the same in every tab: what stops the
// saving and in which tab (a button that goes there), what is not saved yet,
// or that Salvar is for all the tabs. The tabs are { key, label }.
const props = defineProps({
  problems: { type: Array, default: () => [] },
  pending: { type: Array, default: () => [] },
  // A criterion is being written: only its own button saves it.
  writing: { type: Boolean, default: false },
});
const emit = defineEmits(['go']);

const { t } = useI18n();
const pendingText = computed(() =>
  props.pending.length
    ? t('CRM_AI_TEAM.SAVE_STATUS.PENDING', {
        tabs: props.pending.map(tab => tab.label).join(', '),
      })
    : t('CRM_AI_TEAM.SAVE_STATUS.ALL')
);
</script>

<template>
  <div
    role="status"
    class="flex flex-col min-w-0 gap-1 text-xs"
    data-testid="ai-team-save-status"
  >
    <p
      v-if="problems.length"
      class="flex flex-wrap items-center gap-x-2 gap-y-1 m-0 break-words text-n-ruby-11"
      data-testid="ai-team-save-problems"
    >
      <span>{{ t('CRM_AI_TEAM.SAVE_STATUS.PROBLEM') }}</span>
      <button
        v-for="tab in problems"
        :key="tab.key"
        type="button"
        class="p-0 font-medium underline bg-transparent border-0 text-n-ruby-11"
        :data-testid="`ai-team-save-problem-${tab.key}`"
        @click="emit('go', tab.key)"
      >
        {{ tab.label }}
      </button>
    </p>
    <p v-else class="m-0 break-words text-n-slate-11">{{ pendingText }}</p>
    <p
      v-if="writing"
      class="m-0 break-words text-n-amber-11"
      data-testid="ai-team-save-writing"
    >
      {{ t('CRM_AI_TEAM.SAVE_STATUS.WRITING') }}
    </p>
  </div>
</template>
