<script setup>
import { computed } from 'vue';

import Checkbox from 'dashboard/components-next/checkbox/Checkbox.vue';
import NextButton from 'dashboard/components-next/button/Button.vue';

// Bar of the selected notifications of the Caixa de Entrada: it wraps on
// narrow screens instead of cutting the labels.
const props = defineProps({
  selectedCount: { type: Number, default: 0 },
  visibleCount: { type: Number, default: 0 },
  isUpdating: { type: Boolean, default: false },
  limit: { type: Number, default: 100 },
});

const emit = defineEmits(['selectAll', 'clear', 'action']);

const allSelected = computed(
  () =>
    props.selectedCount > 0 &&
    props.selectedCount >= Math.min(props.visibleCount, props.limit)
);
const someSelected = computed(
  () => props.selectedCount > 0 && !allSelected.value
);
const hasSelection = computed(() => props.selectedCount > 0);

const toggleAll = () => {
  if (allSelected.value) emit('clear');
  else emit('selectAll');
};
</script>

<template>
  <div
    class="flex flex-wrap items-center gap-x-2 gap-y-1 px-3 py-2 border-t border-n-weak bg-n-alpha-1 inbox-bulk-bar"
    role="toolbar"
    :aria-label="$t('INBOX.BULK.SELECTED', { count: selectedCount })"
  >
    <label class="flex items-center min-w-0 gap-2 cursor-pointer">
      <Checkbox
        :model-value="allSelected"
        :indeterminate="someSelected"
        data-bulk="select-all"
        @change="toggleAll"
      />
      <span class="text-sm font-medium break-words text-n-slate-12">
        {{
          hasSelection
            ? $t('INBOX.BULK.SELECTED', { count: selectedCount })
            : $t('INBOX.BULK.SELECT_ALL')
        }}
      </span>
    </label>
    <div class="flex flex-wrap items-center gap-1 ltr:ml-auto rtl:mr-auto">
      <NextButton
        v-tooltip.top="$t('INBOX.BULK.READ')"
        icon="i-lucide-mail-open"
        slate
        xs
        ghost
        :aria-label="$t('INBOX.BULK.READ')"
        :disabled="!hasSelection || isUpdating"
        data-bulk="read"
        @click="emit('action', 'read')"
      />
      <NextButton
        v-tooltip.top="$t('INBOX.BULK.UNREAD')"
        icon="i-lucide-mail"
        slate
        xs
        ghost
        :aria-label="$t('INBOX.BULK.UNREAD')"
        :disabled="!hasSelection || isUpdating"
        data-bulk="unread"
        @click="emit('action', 'unread')"
      />
      <NextButton
        v-tooltip.top="$t('INBOX.BULK.DELETE')"
        icon="i-lucide-trash-2"
        ruby
        xs
        ghost
        :aria-label="$t('INBOX.BULK.DELETE')"
        :disabled="!hasSelection || isUpdating"
        data-bulk="delete"
        @click="emit('action', 'delete')"
      />
      <NextButton
        v-tooltip.top="$t('INBOX.BULK.CANCEL')"
        icon="i-lucide-x"
        slate
        xs
        ghost
        :aria-label="$t('INBOX.BULK.CANCEL')"
        data-bulk="cancel"
        @click="emit('clear')"
      />
    </div>
  </div>
</template>
