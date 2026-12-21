<script setup>
import { useI18n } from 'vue-i18n';
import { useMacros } from 'dashboard/composables/useMacros';

// The steps of a macro, as the reply box pickers preview it before it runs.
defineProps({
  macro: {
    type: Object,
    required: true,
  },
});

const { t } = useI18n();
const { resolveMacroActions } = useMacros();
</script>

<template>
  <div class="px-4 py-3">
    <div
      v-for="(action, index) in resolveMacroActions(macro)"
      :key="index"
      class="relative flex flex-col pb-2 group ps-4 last:pb-0 gap-0.5"
    >
      <span
        class="absolute top-1 -bottom-1 w-px start-[3.5px] bg-n-slate-6 group-last:hidden"
      />
      <span
        class="absolute border-2 rounded-full top-1 start-0 size-2 bg-n-solid-1 border-n-weak dark:border-n-slate-6"
      />
      <span class="text-xs text-n-slate-10">
        {{ t(`MACROS.ACTIONS.${action.actionName}`) }}
      </span>
      <span
        v-if="action.actionValue"
        class="text-sm break-words text-n-slate-12"
      >
        {{ action.actionValue }}
      </span>
    </div>
  </div>
</template>
