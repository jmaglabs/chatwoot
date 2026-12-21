<script setup>
import { DTMF_KEYS } from 'dashboard/composables/useTwilioVoiceCall';

// Phone keypad (1-9, *, 0, #): types a number in the Discador and sends
// tones to the customer's phone menu during a call.
defineProps({
  disabled: { type: Boolean, default: false },
  // Keys that make no sense here (the Discador types numbers, not tones).
  // Their place stays empty, so the others keep the order of a phone.
  hiddenKeys: { type: Array, default: () => [] },
  size: {
    type: String,
    default: 'md',
    validator: v => ['sm', 'md'].includes(v),
  },
});

const emit = defineEmits(['press']);

const LETTERS = {
  2: 'ABC',
  3: 'DEF',
  4: 'GHI',
  5: 'JKL',
  6: 'MNO',
  7: 'PQRS',
  8: 'TUV',
  9: 'WXYZ',
};
</script>

<template>
  <div
    class="grid grid-cols-3 gap-2"
    role="group"
    data-test-id="twilio-dialpad"
  >
    <button
      v-for="key in DTMF_KEYS"
      :key="key"
      type="button"
      :disabled="disabled || hiddenKeys.includes(key)"
      :aria-label="key"
      class="flex flex-col items-center justify-center rounded-lg bg-n-alpha-2 hover:bg-n-alpha-3 active:bg-n-alpha-3 text-n-slate-12 disabled:opacity-50 disabled:cursor-not-allowed transition-colors focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-brand"
      :class="[
        size === 'sm' ? 'h-11' : 'h-12',
        { invisible: hiddenKeys.includes(key) },
      ]"
      :data-test-id="`twilio-dialpad-${key}`"
      @click="emit('press', key)"
    >
      <span
        class="font-medium tabular-nums leading-none"
        :class="size === 'sm' ? 'text-base' : 'text-xl'"
      >
        {{ key }}
      </span>
      <span
        v-if="size !== 'sm'"
        class="text-[10px] leading-none text-n-slate-11 mt-1 min-h-[10px]"
      >
        {{ LETTERS[key] || '' }}
      </span>
    </button>
  </div>
</template>
