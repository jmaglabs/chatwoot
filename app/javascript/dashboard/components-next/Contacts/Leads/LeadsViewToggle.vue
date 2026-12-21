<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useLeadsView } from 'dashboard/composables/useLeadsView';
import Button from 'dashboard/components-next/button/Button.vue';

const { t } = useI18n();
const { isBoard, setView } = useLeadsView();

const options = computed(() => [
  {
    key: 'list',
    icon: 'i-lucide-list',
    label: t('CRM_LEADS.VIEW.LIST'),
    isActive: !isBoard.value,
  },
  {
    key: 'board',
    icon: 'i-lucide-square-kanban',
    label: t('CRM_LEADS.VIEW.BOARD'),
    isActive: isBoard.value,
  },
]);
</script>

<template>
  <div
    role="group"
    :aria-label="t('CRM_LEADS.VIEW.LABEL')"
    class="flex items-center gap-0.5 p-0.5 rounded-lg bg-n-alpha-2"
  >
    <Button
      v-for="option in options"
      :key="option.key"
      :icon="option.icon"
      :variant="option.isActive ? 'solid' : 'ghost'"
      :color="option.isActive ? 'blue' : 'slate'"
      size="xs"
      type="button"
      :title="option.label"
      :aria-label="option.label"
      :aria-pressed="option.isActive"
      :data-testid="`leads-view-${option.key}`"
      @click="setView(option.key)"
    />
  </div>
</template>
