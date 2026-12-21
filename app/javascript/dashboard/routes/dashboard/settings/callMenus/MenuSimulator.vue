<script setup>
import { computed, nextTick, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';

import Button from 'dashboard/components-next/button/Button.vue';
import { DIGITS, pressKey, startSimulation } from './menuForm';

// Preview of a menu: the admin presses the keys as the customer would and sees where the call goes. No call, no cost.
// It plays the form on screen (even unsaved) and the saved menus it opens.
const props = defineProps({
  menu: { type: Object, required: true },
  menus: { type: Array, default: () => [] },
  teams: { type: Array, default: () => [] },
  agents: { type: Array, default: () => [] },
});

const { t } = useI18n();
const state = ref(null);
const logRef = ref(null);

const KEYPAD = [...DIGITS.slice(0, 9), '0'];

const isPlayable = computed(
  () =>
    Boolean(props.menu.greeting) &&
    props.menu.options.some(option => option.digit && option.action)
);

const ctx = computed(() => ({
  menuById: id =>
    id && id === props.menu.id
      ? props.menu
      : props.menus.find(menu => menu.id === id),
  teamName: id => props.teams.find(team => team.id === id)?.name,
  agentName: id => {
    const agent = props.agents.find(item => item.id === id);
    return agent && (agent.available_name || agent.name);
  },
}));

const restart = () => {
  state.value = isPlayable.value ? startSimulation(props.menu) : null;
};

const scrollToEnd = async () => {
  await nextTick();
  if (logRef.value) logRef.value.scrollTop = logRef.value.scrollHeight;
};

const press = digit => {
  if (!state.value || state.value.ended) return;
  state.value = pressKey(state.value, digit, ctx.value);
  scrollToEnd();
};

// Any change in the form starts the preview over, so it never shows an old version of the menu.
watch(() => JSON.stringify(props.menu), restart, { immediate: true });

const LINE_CLASS = {
  menu: 'bg-n-alpha-2 text-n-slate-12',
  customer: 'bg-n-brand/10 text-n-slate-12 self-end',
  result: 'bg-n-teal-3 text-n-teal-11',
};

const lineText = line =>
  t(`CALL_MENUS.SIMULATOR.LINES.${line.key}`, line.params || {});
const lineWho = line =>
  t(
    {
      menu: 'CALL_MENUS.SIMULATOR.MENU',
      customer: 'CALL_MENUS.SIMULATOR.CUSTOMER',
      result: 'CALL_MENUS.SIMULATOR.RESULT',
    }[line.kind]
  );

const choiceText = computed(() =>
  state.value?.choices.length
    ? t('CALL_MENUS.SIMULATOR.CHOICE', {
        choice: state.value.choices.join(' › '),
      })
    : ''
);
</script>

<template>
  <section
    class="flex flex-col min-w-0 gap-3 p-4 border rounded-2xl border-n-weak bg-n-solid-2"
    data-test-id="call-menu-simulator"
  >
    <div class="flex flex-col min-w-0 gap-0.5">
      <h2 class="mb-0 text-heading-3 text-n-slate-12">
        {{ t('CALL_MENUS.SIMULATOR.TITLE') }}
      </h2>
      <p class="mb-0 text-sm break-words text-n-slate-11">
        {{ t('CALL_MENUS.SIMULATOR.DESCRIPTION') }}
      </p>
    </div>

    <p
      v-if="!state"
      class="py-6 mb-0 text-sm text-center break-words text-n-slate-11"
      data-test-id="call-menu-simulator-incomplete"
    >
      {{ t('CALL_MENUS.SIMULATOR.INCOMPLETE') }}
    </p>

    <template v-else>
      <ol
        ref="logRef"
        class="flex flex-col gap-2 p-0 m-0 overflow-y-auto list-none max-h-72"
        aria-live="polite"
        data-test-id="call-menu-simulator-log"
      >
        <li
          v-for="(line, index) in state.lines"
          :key="index"
          class="flex flex-col max-w-full gap-0.5 px-3 py-2 text-sm break-words rounded-xl"
          :class="LINE_CLASS[line.kind]"
          :data-kind="line.kind"
        >
          <span class="text-xs opacity-80">{{ lineWho(line) }}</span>
          <span>{{ lineText(line) }}</span>
        </li>
      </ol>

      <p
        v-if="choiceText"
        class="mb-0 text-sm font-medium break-words text-n-slate-12"
        data-test-id="call-menu-simulator-choice"
      >
        {{ choiceText }}
      </p>

      <div
        class="grid grid-cols-3 gap-2"
        role="group"
        :aria-label="t('CALL_MENUS.SIMULATOR.KEYPAD')"
      >
        <Button
          v-for="digit in KEYPAD"
          :key="digit"
          type="button"
          color="slate"
          variant="faded"
          class="justify-center"
          :class="{ 'col-start-2': digit === '0' }"
          :label="digit"
          :aria-label="t('CALL_MENUS.SIMULATOR.PRESS', { digit })"
          :disabled="state.ended"
          :data-test-id="`call-menu-simulator-key-${digit}`"
          @click="press(digit)"
        />
      </div>
      <div class="flex flex-col gap-2 sm:flex-row lg:flex-col">
        <Button
          type="button"
          color="slate"
          variant="faded"
          size="sm"
          class="justify-center w-full"
          :label="t('CALL_MENUS.SIMULATOR.NO_KEY')"
          :disabled="state.ended"
          data-test-id="call-menu-simulator-no-key"
          @click="press(null)"
        />
        <Button
          type="button"
          size="sm"
          color="slate"
          variant="ghost"
          class="justify-center w-full"
          :label="t('CALL_MENUS.SIMULATOR.RESTART')"
          data-test-id="call-menu-simulator-restart"
          @click="restart"
        />
      </div>
      <p class="mb-0 text-xs text-n-slate-10">
        {{ t('CALL_MENUS.SIMULATOR.UNSAVED') }}
      </p>
    </template>
  </section>
</template>
