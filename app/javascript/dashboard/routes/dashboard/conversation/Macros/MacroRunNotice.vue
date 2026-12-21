<script setup>
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { useEmitter } from 'dashboard/composables/emitter';
import { useNarrowTouchScreen } from 'dashboard/composables/useNarrowTouchScreen';
import { useLocale } from 'shared/composables/useLocale';
import { BUS_EVENTS } from 'shared/constants/busEvents';
import MacroRunsAPI from 'dashboard/api/macroRuns';
import Button from 'dashboard/components-next/button/Button.vue';

// One thin line for each macro that waits for the customer's silence in this
// conversation: which one, until when, who started it, and how to stop it.
const props = defineProps({
  // The number of the conversation shown to people.
  conversationId: { type: [Number, String], default: null },
});

const { t } = useI18n();
const { resolvedLocale } = useLocale();
const isPhone = useNarrowTouchScreen();

const runs = ref([]);
const cancellingId = ref(null);

const formatDate = (date, options) =>
  new Intl.DateTimeFormat(resolvedLocale.value, options).format(date);

const wakeTime = run => {
  const date = new Date(run.wake_at * 1000);
  const time = formatDate(date, { hour: '2-digit', minute: '2-digit' });
  if (date.toDateString() === new Date().toDateString()) return time;
  const day = formatDate(date, { day: '2-digit', month: '2-digit' });
  return t('MACROS.SILENCE.DAY_AND_TIME', { day, time });
};

const starter = name =>
  isPhone.value ? name : t('MACROS.SILENCE.STARTED_BY', { name });

const lines = computed(() =>
  runs.value.map(run => ({
    id: run.id,
    macro: run.macro_name,
    status: [
      t('MACROS.SILENCE.WAITS_UNTIL', { time: wakeTime(run) }),
      run.started_by && starter(run.started_by),
    ]
      .filter(Boolean)
      .join(' · '),
  }))
);

let lastRequest = 0;

const load = async () => {
  lastRequest += 1;
  const request = lastRequest;
  let waiting = [];
  try {
    if (props.conversationId) {
      const { data } = await MacroRunsAPI.getWaiting(props.conversationId);
      waiting = data.payload || [];
    }
  } catch (error) {
    // Nothing to show
  }
  if (request === lastRequest) runs.value = waiting;
};

const cancel = async runId => {
  cancellingId.value = runId;
  try {
    await MacroRunsAPI.cancel(props.conversationId, runId);
    useAlert(t('MACROS.SILENCE.CANCELLED'));
    await load();
  } catch (error) {
    useAlert(t('MACROS.ERROR'));
  } finally {
    cancellingId.value = null;
  }
};

watch(
  () => props.conversationId,
  () => {
    runs.value = [];
    load();
  },
  { immediate: true }
);
useEmitter(BUS_EVENTS.MACRO_RUN_UPDATED, data => {
  if (String(data?.conversation_id) === String(props.conversationId)) load();
});
useEmitter(BUS_EVENTS.WEBSOCKET_RECONNECT, load);
</script>

<template>
  <div role="status">
    <div
      v-for="line in lines"
      :key="line.id"
      data-testid="macro-run-notice"
      class="flex items-center min-w-0 gap-1.5 mx-2 text-xs rounded-lg bg-n-slate-3 text-n-slate-11 ps-3 pe-1.5 py-1"
      :class="isPhone ? 'mt-1.5' : 'mt-2'"
    >
      <span
        aria-hidden="true"
        class="i-lucide-hourglass size-3.5 shrink-0 text-n-slate-10"
      />
      <!-- The status goes to its own line when it does not fit beside the name. -->
      <span class="flex flex-wrap items-center min-w-0 grow gap-x-1.5">
        <span
          class="max-w-full font-medium truncate text-n-slate-12"
          :title="line.macro"
        >
          {{ line.macro }}
        </span>
        <span class="max-w-full break-words line-clamp-3" :title="line.status">
          {{ line.status }}
        </span>
      </span>
      <Button
        data-testid="macro-run-cancel"
        ghost
        slate
        xs
        type="button"
        class="shrink-0"
        :class="{
          'relative !h-8 !px-3 after:absolute after:inset-x-0 after:-inset-y-1.5':
            isPhone,
        }"
        :label="t('MACROS.SILENCE.CANCEL')"
        :is-loading="cancellingId === line.id"
        :disabled="cancellingId === line.id"
        @click="cancel(line.id)"
      />
    </div>
  </div>
</template>
