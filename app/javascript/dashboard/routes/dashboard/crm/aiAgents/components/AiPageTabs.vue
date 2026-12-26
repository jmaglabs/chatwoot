<script setup>
import { ref } from 'vue';

// The tabs of an AI page whose open tab is in the address (?aba=), and of the
// dialog of the Curador, Auditor e Treinador.
// Not the shared TabBar: its fixed height cuts or pushes the long pt-BR names
// off a 320px screen. Here each name may wrap. Two columns on a phone, one
// row from the small breakpoint on. A tab may bring an icon (the blocks of
// Uso e auditoria da IA) and a problem: a text that marks what must be fixed
// in it, seen from the other tabs.
// Keyboard: Tab reaches the open tab, the arrows, Home and End move among them
// and Enter or Space opens one. idPrefix ties each tab to its panel
// (`${idPrefix}-tab-${key}` and `${idPrefix}-panel-${key}`).
const props = defineProps({
  tabs: { type: Array, required: true },
  active: { type: String, required: true },
  testidPrefix: { type: String, required: true },
  idPrefix: { type: String, default: '' },
  label: { type: String, default: '' },
});
const emit = defineEmits(['select']);

const list = ref(null);
const tabId = key => (props.idPrefix ? `${props.idPrefix}-tab-${key}` : null);
const panelId = key =>
  props.idPrefix ? `${props.idPrefix}-panel-${key}` : null;

const STEPS = { ArrowRight: 1, ArrowDown: 1, ArrowLeft: -1, ArrowUp: -1 };
const onKeydown = (event, index) => {
  const last = props.tabs.length - 1;
  let next;
  if (event.key === 'Home') next = 0;
  else if (event.key === 'End') next = last;
  else if (STEPS[event.key]) {
    const sideways = ['ArrowRight', 'ArrowLeft'].includes(event.key);
    const mirrored =
      sideways && getComputedStyle(list.value).direction === 'rtl';
    const step = mirrored ? -STEPS[event.key] : STEPS[event.key];
    next = (index + step + props.tabs.length) % props.tabs.length;
  } else return;
  event.preventDefault();
  list.value?.querySelectorAll('[role="tab"]')[next]?.focus();
};
</script>

<template>
  <div
    ref="list"
    role="tablist"
    :aria-label="label || null"
    class="grid w-full grid-cols-2 gap-1 p-0.5 rounded-lg sm:flex sm:flex-wrap sm:w-auto bg-n-alpha-1 dark:bg-n-solid-1"
  >
    <button
      v-for="(tab, index) in tabs"
      :id="tabId(tab.key)"
      :key="tab.key"
      type="button"
      role="tab"
      :aria-selected="tab.key === active"
      :aria-controls="panelId(tab.key)"
      :tabindex="tab.key === active ? 0 : -1"
      :data-testid="`${testidPrefix}-${tab.key}`"
      class="px-3 py-1.5 text-sm leading-tight text-center break-words rounded-md border-0 outline outline-1 transition-colors duration-200 hover:text-n-brand focus-visible:outline-2 focus-visible:outline-n-brand"
      :class="
        tab.key === active
          ? 'bg-n-solid-active text-n-blue-11 shadow-sm outline-n-container'
          : 'bg-transparent text-n-slate-10 outline-transparent'
      "
      @click="emit('select', tab.key)"
      @keydown="onKeydown($event, index)"
    >
      <span
        v-if="tab.icon"
        :class="tab.icon"
        class="inline-block align-[-0.15em] size-4 me-1.5 shrink-0"
        aria-hidden="true"
      />{{ tab.label
      }}<template v-if="tab.problem">
        <span
          class="inline-block align-[-0.15em] size-4 ms-1.5 shrink-0 i-lucide-circle-alert text-n-ruby-11"
          aria-hidden="true"
        />
        <span class="sr-only">{{ `, ${tab.problem}` }}</span>
      </template>
    </button>
  </div>
</template>
