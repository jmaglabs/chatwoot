<script setup>
import { onMounted, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAccount } from 'dashboard/composables/useAccount';
import CrmFollowupsAPI from 'dashboard/api/crmFollowups';
import Button from 'dashboard/components-next/button/Button.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import { formatDateTime } from '../../funnels/helpers/time';
import {
  TONE_CLASSES,
  eventText,
  eventTone,
  isActiveRun,
  runTone,
} from '../helpers/runs';

// "Runs" tab of the builder: the last runs of the flow, each with its
// timeline (what was sent, waited, decided and why it ended).
const props = defineProps({
  flowId: { type: Number, required: true },
});

const { t, te, locale } = useI18n();
const { accountScopedRoute } = useAccount();

const runs = ref([]);
const isLoading = ref(true);
const hasError = ref(false);
const openRunIds = ref([]);
let loadCount = 0;

const load = async () => {
  loadCount += 1;
  const current = loadCount;
  isLoading.value = true;
  hasError.value = false;
  try {
    const { data } = await CrmFollowupsAPI.getRuns(props.flowId);
    if (current !== loadCount) return;
    runs.value = data.payload || [];
  } catch (error) {
    if (current === loadCount) hasError.value = true;
  } finally {
    if (current === loadCount) isLoading.value = false;
  }
};

const toggle = id => {
  openRunIds.value = openRunIds.value.includes(id)
    ? openRunIds.value.filter(item => item !== id)
    : [...openRunIds.value, id];
};

const statusText = run => {
  if (isActiveRun(run) && run.paused_at) {
    return t('CRM_FOLLOWUPS.SITUATIONS.paused');
  }
  if (run.status === 'waiting' && run.wake_at) {
    return t('CRM_FOLLOWUPS.RUNS.WAITING_UNTIL', {
      time: formatDateTime(locale.value, run.wake_at),
    });
  }
  return t(`CRM_FOLLOWUPS.RUN_STATUSES.${run.status}`);
};

const endText = run => {
  if (isActiveRun(run) || !run.end_reason) return '';
  const key = `CRM_FOLLOWUPS.END_REASONS.${run.end_reason}`;
  return te(key) ? t(key) : '';
};

const describeEvent = event =>
  eventText(event, { t, te, locale: locale.value });

onMounted(load);
watch(() => props.flowId, load);

defineExpose({ load });
</script>

<template>
  <section class="flex flex-col gap-3" data-test="flow-runs">
    <div class="flex items-center justify-between gap-3">
      <p class="mb-0 text-sm text-n-slate-11">
        {{ t('CRM_FOLLOWUPS.RUNS.DESCRIPTION') }}
      </p>
      <Button
        :label="t('CRM_FOLLOWUPS.RUNS.RELOAD')"
        icon="i-lucide-refresh-cw"
        size="sm"
        color="slate"
        variant="faded"
        type="button"
        :disabled="isLoading"
        @click="load"
      />
    </div>

    <div v-if="isLoading" class="flex justify-center py-10">
      <Spinner />
    </div>
    <div
      v-else-if="hasError"
      class="flex flex-col items-center gap-3 py-10 text-center"
    >
      <p role="alert" class="mb-0 text-sm text-n-ruby-11">
        {{ t('CRM_FOLLOWUPS.RUNS.LOAD_ERROR') }}
      </p>
      <Button
        :label="t('CRM_FOLLOWUPS.RETRY')"
        size="sm"
        color="slate"
        variant="faded"
        type="button"
        @click="load"
      />
    </div>
    <p
      v-else-if="!runs.length"
      class="py-10 mb-0 text-sm text-center text-n-slate-11"
    >
      {{ t('CRM_FOLLOWUPS.RUNS.EMPTY') }}
    </p>
    <ul
      v-else
      class="flex flex-col m-0 list-none border divide-y rounded-xl border-n-weak divide-n-weak"
    >
      <li
        v-for="run in runs"
        :key="run.id"
        class="flex flex-col gap-2 px-4 py-3"
        data-test="run"
      >
        <div class="flex flex-wrap items-center gap-x-3 gap-y-1">
          <RouterLink
            v-if="run.conversation"
            :to="
              accountScopedRoute('inbox_conversation', {
                conversation_id: run.conversation.display_id,
              })
            "
            class="text-sm font-medium text-n-slate-12 hover:underline"
          >
            {{
              run.conversation.contact_name ||
              t('CRM_FOLLOWUPS.RUNS.CONVERSATION', {
                id: run.conversation.display_id,
              })
            }}
          </RouterLink>
          <span
            class="px-2 py-0.5 text-xs rounded-full"
            :class="TONE_CLASSES[runTone(run.status)]"
          >
            {{ statusText(run) }}
          </span>
          <span class="text-xs text-n-slate-11">
            {{ formatDateTime(locale, run.created_at) }}
          </span>
          <span v-if="endText(run)" class="text-xs text-n-slate-11">
            {{ endText(run) }}
          </span>
          <Button
            :label="
              openRunIds.includes(run.id)
                ? t('CRM_FOLLOWUPS.RUNS.HIDE_TIMELINE')
                : t('CRM_FOLLOWUPS.RUNS.SHOW_TIMELINE')
            "
            size="xs"
            color="slate"
            variant="ghost"
            type="button"
            class="ms-auto"
            :aria-expanded="openRunIds.includes(run.id)"
            data-test="run-toggle"
            @click="toggle(run.id)"
          />
        </div>
        <ol
          v-if="openRunIds.includes(run.id)"
          class="flex flex-col gap-2 py-1 m-0 list-none border-n-weak ms-1 ps-4 border-s"
          data-test="run-timeline"
        >
          <li
            v-for="event in run.events || []"
            :key="event.id"
            class="flex flex-col gap-0.5"
          >
            <span
              class="text-sm break-words"
              :class="
                eventTone(event.kind) === 'failure'
                  ? 'text-n-ruby-11'
                  : 'text-n-slate-12'
              "
            >
              {{ describeEvent(event) }}
            </span>
            <span class="text-xs text-n-slate-11">
              {{ formatDateTime(locale, event.created_at) }}
            </span>
          </li>
        </ol>
      </li>
    </ul>
  </section>
</template>
