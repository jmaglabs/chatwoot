<script setup>
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import Button from 'dashboard/components-next/button/Button.vue';
import Checkbox from 'dashboard/components-next/checkbox/Checkbox.vue';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';

// Over the queue of suggestions: how many wait, "Selecionar todas as
// mostradas" and, with some selected, Aprovar N and Rejeitar N, which ask first.
const props = defineProps({
  total: { type: Number, default: 0 },
  selectedCount: { type: Number, default: 0 },
  allSelected: { type: Boolean, default: false },
  // { done, total } while a review runs.
  progress: { type: Object, default: null },
  disabled: { type: Boolean, default: false },
});
const emit = defineEmits(['toggleAll', 'review']);

const { t } = useI18n();
const dialog = ref(null);
const action = ref('approve');

const locked = computed(() => props.disabled || Boolean(props.progress));
const approving = computed(() => action.value === 'approve');
const count = computed(() => props.selectedCount);
const title = computed(() =>
  approving.value
    ? t(
        'CRM_KNOWLEDGE_SUGGESTIONS.BULK.APPROVE_TITLE',
        { count: count.value },
        count.value
      )
    : t(
        'CRM_KNOWLEDGE_SUGGESTIONS.BULK.REJECT_TITLE',
        { count: count.value },
        count.value
      )
);
const text = computed(() =>
  approving.value
    ? t('CRM_KNOWLEDGE_SUGGESTIONS.BULK.APPROVE_TEXT')
    : t('CRM_KNOWLEDGE_SUGGESTIONS.BULK.REJECT_TEXT')
);
const confirmLabel = computed(() =>
  approving.value
    ? t('CRM_KNOWLEDGE_SUGGESTIONS.BULK.APPROVE', { count: count.value })
    : t('CRM_KNOWLEDGE_SUGGESTIONS.BULK.REJECT', { count: count.value })
);

const ask = value => {
  action.value = value;
  dialog.value?.open();
};
const confirm = () => {
  dialog.value?.close();
  emit('review', action.value);
};
</script>

<template>
  <div
    class="flex flex-wrap items-center gap-x-4 gap-y-2 min-w-0"
    data-testid="suggestions-bulk"
  >
    <label class="flex items-center gap-2 min-w-0 mb-0 text-xs text-n-slate-12">
      <Checkbox
        class="shrink-0"
        data-testid="suggestions-select-all"
        :model-value="allSelected"
        :indeterminate="selectedCount > 0 && !allSelected"
        :disabled="locked"
        @update:model-value="emit('toggleAll', $event)"
      />
      <span class="break-words">
        {{ t('CRM_KNOWLEDGE_SUGGESTIONS.BULK.SELECT_ALL') }}
      </span>
    </label>
    <span
      class="text-xs break-words text-n-slate-11"
      data-testid="suggestions-waiting"
    >
      {{ t('CRM_KNOWLEDGE_SUGGESTIONS.WAITING', { count: total }, total) }}
    </span>
    <p
      v-if="progress"
      role="status"
      class="mb-0 text-xs break-words text-n-slate-11"
      data-testid="suggestions-bulk-progress"
    >
      {{ t('CRM_KNOWLEDGE_SUGGESTIONS.BULK.PROGRESS', progress) }}
    </p>
    <div
      v-else-if="selectedCount"
      class="flex flex-wrap items-center gap-2 w-full"
      data-testid="suggestions-bulk-actions"
    >
      <span class="text-xs font-medium text-n-slate-12">
        {{ t('CRM_KNOWLEDGE_SUGGESTIONS.BULK.SELECTED', { count }, count) }}
      </span>
      <Button
        data-testid="suggestions-bulk-approve"
        :label="t('CRM_KNOWLEDGE_SUGGESTIONS.BULK.APPROVE', { count })"
        icon="i-lucide-check"
        size="xs"
        type="button"
        :disabled="locked"
        @click="ask('approve')"
      />
      <Button
        data-testid="suggestions-bulk-reject"
        :label="t('CRM_KNOWLEDGE_SUGGESTIONS.BULK.REJECT', { count })"
        icon="i-lucide-x"
        variant="faded"
        color="ruby"
        size="xs"
        type="button"
        :disabled="locked"
        @click="ask('reject')"
      />
    </div>
    <Dialog
      ref="dialog"
      :type="approving ? 'edit' : 'alert'"
      :title="title"
      :description="text"
      :confirm-button-label="confirmLabel"
      :cancel-button-label="t('CRM_KNOWLEDGE_SUGGESTIONS.BULK.CANCEL')"
      @confirm="confirm"
    />
  </div>
</template>
