<script setup>
// One line of the menu organizer: drag it, or use the arrows (phone and
// keyboard), and show or hide it.
import { nextTick } from 'vue';
import Button from 'dashboard/components-next/button/Button.vue';
import Icon from 'dashboard/components-next/icon/Icon.vue';

defineProps({
  kind: { type: String, required: true }, // 'section' or 'item'
  label: { type: String, required: true },
  icon: { type: [String, Object, Function], default: '' },
  isFirst: { type: Boolean, default: false },
  isLast: { type: Boolean, default: false },
});
const emit = defineEmits(['move']);
const isShown = defineModel('isShown', { type: Boolean, default: true });

// The arrow turns off at the end of the list: the focus goes to the other one,
// so the keyboard does not lose its place.
const move = async (step, { currentTarget: arrow }) => {
  const opposite =
    step < 0 ? arrow.nextElementSibling : arrow.previousElementSibling;
  emit('move', step);
  await nextTick();
  (arrow.disabled ? opposite : arrow).focus();
};
</script>

<template>
  <div
    class="flex items-center gap-1 px-2 text-sm rounded-lg min-h-10 text-n-slate-12 hover:bg-n-alpha-1"
  >
    <span
      :data-drag="kind"
      class="grid flex-shrink-0 place-content-center h-9 w-6 cursor-grab touch-none"
      aria-hidden="true"
    >
      <span class="i-lucide-grip-vertical size-4 text-n-slate-10" />
    </span>
    <div
      class="flex items-center flex-1 min-w-0"
      :class="{ 'opacity-50': !isShown }"
    >
      <slot>
        <Icon v-if="icon" :icon="icon" class="flex-shrink-0 me-2 size-4" />
        <span class="min-w-0 py-1 break-words">{{ label }}</span>
      </slot>
    </div>
    <div class="flex items-center flex-shrink-0">
      <Button
        ghost
        slate
        sm
        type="button"
        icon="i-lucide-arrow-up"
        :disabled="isFirst"
        :aria-label="$t('NAV_HUB.ORGANIZE.MOVE_UP', { name: label })"
        @click="move(-1, $event)"
      />
      <Button
        ghost
        slate
        sm
        type="button"
        icon="i-lucide-arrow-down"
        :disabled="isLast"
        :aria-label="$t('NAV_HUB.ORGANIZE.MOVE_DOWN', { name: label })"
        @click="move(1, $event)"
      />
      <Button
        ghost
        slate
        sm
        type="button"
        :icon="isShown ? 'i-lucide-eye' : 'i-lucide-eye-off'"
        :aria-label="
          isShown
            ? $t('NAV_HUB.ORGANIZE.HIDE', { name: label })
            : $t('NAV_HUB.ORGANIZE.SHOW', { name: label })
        "
        :title="
          isShown
            ? $t('NAV_HUB.ORGANIZE.HIDE', { name: label })
            : $t('NAV_HUB.ORGANIZE.SHOW', { name: label })
        "
        @click="isShown = !isShown"
      />
    </div>
  </div>
</template>
