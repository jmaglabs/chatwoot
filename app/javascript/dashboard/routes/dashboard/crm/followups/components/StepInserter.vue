<script setup>
import { computed, inject, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { vOnClickOutside } from '@vueuse/components';
import DropdownMenu from 'dashboard/components-next/dropdown-menu/DropdownMenu.vue';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import {
  BRANCHING_TYPES,
  LIMITS,
  STEP_ICONS,
  STEP_TYPES,
} from '../helpers/constants';

// The "+" between two steps: opens the list of step types and adds the chosen
// one at this place of the flow.
const props = defineProps({
  parentId: { type: String, default: null },
  branch: { type: String, default: null },
  index: { type: Number, required: true },
  depth: { type: Number, default: 1 },
});

const { t } = useI18n();
const builder = inject('followupBuilder');

const isOpen = ref(false);

const isFull = computed(() => builder.stepCount.value >= LIMITS.MAX_STEPS);

const items = computed(() =>
  STEP_TYPES.map(type => ({
    label: t(`CRM_FOLLOWUPS.STEP_TYPES.${type}`),
    value: type,
    action: 'insert',
    icon: STEP_ICONS[type],
    // Branches of a step at the deepest level would go past the limit.
    disabled: BRANCHING_TYPES.includes(type) && props.depth >= LIMITS.MAX_DEPTH,
  }))
);

const close = () => {
  isOpen.value = false;
};

const onAction = ({ value }) => {
  close();
  builder.insert(
    { parentId: props.parentId, branch: props.branch, index: props.index },
    value
  );
};
</script>

<template>
  <div
    v-on-click-outside="close"
    class="relative flex justify-center"
    @keydown.esc="close"
  >
    <button
      type="button"
      class="flex items-center justify-center rounded-full size-6 border border-n-weak bg-n-solid-1 text-n-slate-11 hover:text-n-slate-12 hover:bg-n-alpha-2 disabled:opacity-50 disabled:cursor-not-allowed"
      :aria-label="t('CRM_FOLLOWUPS.BUILDER.ADD_STEP')"
      :title="
        isFull
          ? t('CRM_FOLLOWUPS.BUILDER.TOO_MANY_STEPS', { max: LIMITS.MAX_STEPS })
          : t('CRM_FOLLOWUPS.BUILDER.ADD_STEP')
      "
      :disabled="isFull || builder.isReadOnly.value"
      aria-haspopup="menu"
      :aria-expanded="isOpen"
      data-test="step-inserter"
      @click="isOpen = !isOpen"
    >
      <Icon icon="i-lucide-plus" class="size-3.5" />
    </button>
    <DropdownMenu
      v-if="isOpen"
      :menu-items="items"
      class="top-full mt-1 w-56 ltr:left-1/2 rtl:right-1/2 ltr:-translate-x-1/2 rtl:translate-x-1/2"
      @action="onAction"
    />
  </div>
</template>
