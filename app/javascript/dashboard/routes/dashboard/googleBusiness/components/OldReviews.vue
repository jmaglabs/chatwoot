<script setup>
// The old reviews without an answer (administrators): open() shows how many and
// what the AI should cost, then a yes. While it writes, how far it got; after,
// how it ended, while some of what it wrote waits. Nothing goes to Google from
// here.
import {
  computed,
  onActivated,
  onBeforeUnmount,
  onDeactivated,
  onMounted,
  ref,
} from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { useEmitter } from 'dashboard/composables/emitter';
import { BUS_EVENTS } from 'shared/constants/busEvents';
import GoogleBusinessReviewsAPI from 'dashboard/api/googleBusinessReviews';
import Button from 'dashboard/components-next/button/Button.vue';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import { noteText } from '../../crm/aiAgents/backgroundRuns';
import { formatUsd } from '../../settings/crmAi/helpers';
import { aiProblemText } from '../aiProblem';

const props = defineProps({
  // The one of the filter, or '' for all.
  profileId: { type: String, default: '' },
  profileTitle: { type: String, default: '' },
  // Whether what the AI did for other profiles stays out. While it works for one of them,
  // nothing starts here, so that one shows anyway.
  ownRunOnly: { type: Boolean, default: false },
});

const POLL_MS = 5000;
const DISMISSED_KEY = 'google-old-reviews-dismissed';

const { t, locale } = useI18n();

const dialog = ref(null);
const estimate = ref(null);
const run = ref(null);
const error = ref('');
const busy = ref('');
const dismissed = ref(Number(localStorage.getItem(DISMISSED_KEY)) || 0);

const usd = cents => formatUsd(cents, locale.value);
const isRunning = computed(() => run.value?.status === 'running');
// Without a profile it is of all of them.
const isOfOthers = computed(
  () =>
    Boolean(run.value?.profile_id) &&
    String(run.value.profile_id) !== props.profileId
);
// It wrote answers and somebody already decided all of them.
const isSettled = computed(
  () => run.value?.created > 0 && run.value.waiting === 0
);
const isShown = computed(
  () =>
    Boolean(run.value) &&
    (isRunning.value ||
      (!isSettled.value &&
        !(props.ownRunOnly && isOfOthers.value) &&
        run.value.finished_at !== dismissed.value))
);
const isStopped = computed(
  () => Boolean(run.value?.stopped) || run.value?.status === 'error'
);
const percent = computed(() =>
  run.value?.total
    ? Math.min(100, Math.floor((run.value.processed / run.value.total) * 100))
    : 0
);
// Whose answers the AI writes, when they are not the ones on the screen.
const runName = computed(() => {
  if (isOfOthers.value) return run.value.profile_title || '';
  return props.profileId && !run.value?.profile_id
    ? t('GOOGLE_BUSINESS.REVIEWS.OLD.EVERY_PROFILE')
    : '';
});
const runText = computed(() => {
  const { created, processed, total } = run.value;
  if (isRunning.value)
    return runName.value
      ? t('GOOGLE_BUSINESS.REVIEWS.OLD.RUNNING_OF', {
          name: runName.value,
          processed,
          total,
        })
      : t('GOOGLE_BUSINESS.REVIEWS.OLD.RUNNING', { processed, total });
  return t(
    'GOOGLE_BUSINESS.REVIEWS.OLD.DONE',
    { count: created, total },
    created
  );
});
const runNote = computed(() => {
  if (isRunning.value) return '';
  const { processed, created } = run.value;
  return noteText(t, {
    ...run.value,
    kind: 'google_review_replies',
    failed: processed - created,
  });
});
const canStart = computed(
  () =>
    estimate.value?.count > 0 &&
    !estimate.value.problem &&
    !isRunning.value &&
    !busy.value
);

let timer = null;
let isGone = false;
const stopPolling = () => clearTimeout(timer);
const show = data => {
  estimate.value = data.estimate;
  run.value = data.run;
};
// Whether it worked.
const load = async () => {
  stopPolling();
  try {
    const { data } = await GoogleBusinessReviewsAPI.getBacklog({
      profileId: props.profileId || undefined,
    });
    show(data);
    return true;
  } catch {
    return false;
  } finally {
    stopPolling();
    if (isRunning.value && !isGone) timer = setTimeout(load, POLL_MS);
  }
};

const open = async () => {
  estimate.value = null;
  error.value = '';
  dialog.value?.open();
  if (!(await load())) error.value = t('GOOGLE_BUSINESS.REQUEST_ERROR');
};

const request = async (name, action) => {
  busy.value = name;
  error.value = '';
  try {
    show((await action()).data);
    return true;
  } catch (failure) {
    error.value =
      failure?.response?.data?.message || t('GOOGLE_BUSINESS.REQUEST_ERROR');
    return false;
  } finally {
    busy.value = '';
  }
};
const start = async () => {
  if (!canStart.value) return;
  const worked = await request('start', () =>
    GoogleBusinessReviewsAPI.startBacklog({
      profileId: props.profileId || undefined,
      count: estimate.value.count,
    })
  );
  if (!worked) return;
  dialog.value?.close();
  timer = setTimeout(load, POLL_MS);
};
const cancel = async () => {
  const worked = await request('cancel', () =>
    GoogleBusinessReviewsAPI.cancelBacklog({
      profileId: props.profileId || undefined,
    })
  );
  if (!worked) useAlert(error.value);
};
const dismiss = () => {
  dismissed.value = run.value.finished_at;
  localStorage.setItem(DISMISSED_KEY, String(dismissed.value));
};

onMounted(load);
// Somebody answered or refused one, on this screen or another.
useEmitter(BUS_EVENTS.GOOGLE_BUSINESS_REVIEWS_UPDATED, () => {
  if (!isGone) load();
});
// The page is kept alive.
onActivated(() => {
  if (isGone) load();
  isGone = false;
});
const leave = () => {
  isGone = true;
  stopPolling();
};
onDeactivated(leave);
onBeforeUnmount(leave);

defineExpose({ open });
</script>

<template>
  <div class="contents">
    <div
      v-if="isShown"
      role="status"
      class="flex flex-col min-w-0 gap-2 px-4 py-3 text-sm rounded-xl"
      :class="
        isStopped
          ? 'bg-n-amber-3 text-n-amber-12'
          : 'bg-n-alpha-1 text-n-slate-12'
      "
      data-testid="google-old-run"
    >
      <div class="flex items-start justify-between min-w-0 gap-2">
        <div class="flex flex-col min-w-0 gap-1">
          <span class="break-words" data-testid="google-old-text">
            {{ runText }}
          </span>
          <span
            v-if="runNote"
            class="break-words"
            data-testid="google-old-note"
          >
            {{ runNote }}
          </span>
          <span class="text-xs break-words">
            {{
              t('GOOGLE_BUSINESS.REVIEWS.OLD.SPENT', {
                cost: usd(run.cost_cents),
              })
            }}
          </span>
        </div>
        <Button
          v-if="isRunning"
          type="button"
          size="sm"
          variant="faded"
          color="slate"
          class="shrink-0"
          :label="t('GOOGLE_BUSINESS.REVIEWS.OLD.STOP')"
          :is-loading="busy === 'cancel'"
          :disabled="!!busy"
          data-testid="google-old-stop"
          @click="cancel"
        />
        <Button
          v-else
          type="button"
          size="xs"
          variant="ghost"
          color="slate"
          icon="i-lucide-x"
          class="shrink-0"
          :aria-label="t('GOOGLE_BUSINESS.REVIEWS.OLD.DISMISS')"
          data-testid="google-old-dismiss"
          @click="dismiss"
        />
      </div>
      <div
        v-if="isRunning"
        class="w-full h-1.5 overflow-hidden rounded-full bg-n-slate-4"
        role="progressbar"
        :aria-valuenow="percent"
        aria-valuemin="0"
        aria-valuemax="100"
        :aria-label="t('GOOGLE_BUSINESS.REVIEWS.OLD.TITLE')"
      >
        <div
          class="h-full rounded-full bg-n-blue-9 transition-[width] motion-reduce:transition-none"
          :style="{ width: `${percent}%` }"
        />
      </div>
    </div>

    <Dialog
      ref="dialog"
      :title="t('GOOGLE_BUSINESS.REVIEWS.OLD.TITLE')"
      :description="t('GOOGLE_BUSINESS.REVIEWS.OLD.DESCRIPTION')"
      :confirm-button-label="t('GOOGLE_BUSINESS.REVIEWS.OLD.CONFIRM')"
      :disable-confirm-button="!canStart"
      :is-loading="busy === 'start'"
      overflow-y-auto
      @confirm="start"
    >
      <div
        class="flex flex-col min-w-0 gap-2 text-sm text-n-slate-12"
        aria-live="polite"
        data-testid="google-old-dialog"
      >
        <span v-if="!estimate && !error" class="flex items-center gap-2">
          <Spinner :size="16" />
          {{ t('GOOGLE_BUSINESS.REVIEWS.OLD.COUNTING') }}
        </span>
        <template v-if="estimate">
          <span v-if="profileTitle" class="break-words text-n-slate-11">
            {{
              t('GOOGLE_BUSINESS.REVIEWS.OLD.PROFILE', { name: profileTitle })
            }}
          </span>
          <span class="font-medium break-words" data-testid="google-old-count">
            {{
              estimate.count
                ? t(
                    'GOOGLE_BUSINESS.REVIEWS.OLD.COUNT',
                    { count: estimate.count },
                    estimate.count
                  )
                : t('GOOGLE_BUSINESS.REVIEWS.OLD.NONE')
            }}
          </span>
          <template v-if="estimate.count">
            <span class="break-words" data-testid="google-old-cost">
              {{
                t('GOOGLE_BUSINESS.REVIEWS.OLD.COST', {
                  cost: usd(estimate.total_cents),
                  cap: usd(estimate.cap_cents),
                })
              }}
            </span>
            <span
              v-if="estimate.over_budget"
              class="px-3 py-2 break-words rounded-lg bg-n-amber-3 text-n-amber-12"
              data-testid="google-old-over-budget"
            >
              {{
                t('GOOGLE_BUSINESS.REVIEWS.OLD.OVER_BUDGET', {
                  amount: usd(estimate.remaining_cents),
                })
              }}
            </span>
          </template>
          <span
            v-if="estimate.problem"
            role="alert"
            class="px-3 py-2 break-words rounded-lg bg-n-amber-3 text-n-amber-12"
            data-testid="google-old-problem"
          >
            {{ aiProblemText(t, estimate.problem) }}
          </span>
          <div
            v-if="isRunning"
            class="flex flex-wrap items-center justify-between min-w-0 gap-2"
            data-testid="google-old-already"
          >
            <span class="flex-1 min-w-0 break-words basis-48">
              {{
                runName
                  ? t('GOOGLE_BUSINESS.REVIEWS.OLD.ALREADY_OF', {
                      name: runName,
                    })
                  : t('GOOGLE_BUSINESS.REVIEWS.OLD.ALREADY')
              }}
            </span>
            <Button
              type="button"
              size="sm"
              variant="faded"
              color="slate"
              class="shrink-0"
              :label="t('GOOGLE_BUSINESS.REVIEWS.OLD.STOP')"
              :is-loading="busy === 'cancel'"
              :disabled="!!busy"
              data-testid="google-old-already-stop"
              @click="cancel"
            />
          </div>
        </template>
        <span
          v-if="error"
          role="alert"
          class="px-3 py-2 break-words rounded-lg bg-n-ruby-3 text-n-ruby-12"
          data-testid="google-old-error"
        >
          {{ error }}
        </span>
      </div>
    </Dialog>
  </div>
</template>
