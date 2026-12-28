<script setup>
import { useI18n } from 'vue-i18n';
import Icon from 'dashboard/components-next/icon/Icon.vue';

// Shows the flow as a board or as a list.
defineProps({
  view: { type: String, required: true },
  textScope: { type: String, required: true },
});
const emit = defineEmits(['change']);
const { t } = useI18n();

const VIEWS = [
  { value: 'canvas', icon: 'i-lucide-workflow' },
  { value: 'list', icon: 'i-lucide-list' },
];
</script>

<template>
  <div
    class="flex p-0.5 rounded-lg bg-n-alpha-2"
    role="group"
    data-test="editor-view"
  >
    <button
      v-for="option in VIEWS"
      :key="option.value"
      type="button"
      class="flex items-center gap-1 px-2 py-1 text-xs rounded-md"
      :class="
        view === option.value
          ? 'bg-n-solid-1 text-n-slate-12 shadow-sm'
          : 'text-n-slate-11 hover:text-n-slate-12'
      "
      :aria-pressed="view === option.value"
      :data-test="`view-${option.value}`"
      @click="emit('change', option.value)"
    >
      <Icon :icon="option.icon" class="size-3.5" />
      {{ t(`${textScope}.VIEW.${option.value}`) }}
    </button>
  </div>
</template>
