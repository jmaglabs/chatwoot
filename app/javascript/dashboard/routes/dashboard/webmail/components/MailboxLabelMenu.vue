<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import DropdownMenu from 'dashboard/components-next/dropdown-menu/DropdownMenu.vue';

// Label picker used by the list "more" menu and the read view labels button.
const props = defineProps({
  labels: { type: Array, default: () => [] },
  // Titles shown with a check mark (labels the thread already has).
  selected: { type: Array, default: () => [] },
});

const emit = defineEmits(['select']);

const { t } = useI18n();

const menuItems = computed(() =>
  props.labels.map(label => ({
    label: label.title,
    value: label.title,
    action: 'label',
    color: label.color,
    isSelected: props.selected.includes(label.title),
  }))
);
</script>

<template>
  <DropdownMenu
    :menu-items="menuItems"
    show-search
    :search-placeholder="t('WEBMAIL.LABELS.SEARCH')"
    empty-state-message="WEBMAIL.LABELS.EMPTY"
    class="max-h-80 w-60"
    @action="emit('select', $event.value)"
  >
    <template #icon="{ item }">
      <span
        class="size-2 flex-shrink-0 rounded-sm"
        :style="{ background: item.color }"
      />
    </template>
    <template #trailing-icon="{ item }">
      <span
        v-if="item.isSelected"
        class="i-lucide-check size-3.5 flex-shrink-0 text-n-slate-11 ltr:ml-auto rtl:mr-auto"
      />
    </template>
  </DropdownMenu>
</template>
