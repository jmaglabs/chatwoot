<script setup>
// "Responder todos com IA" (administrators): open() shows how many replies and
// what the AI should cost, then a yes. While it replies, how far it got; after,
// how it ended and what stayed for a person.
import {
  computed,
  onActivated,
  onBeforeUnmount,
  onDeactivated,
  onMounted,
  ref,
} from 'vue';
import { useI18n } from 'vue-i18n';
import { useDebounceFn } from '@vueuse/core';
import { useAlert } from 'dashboard/composables';
import { useAccount } from 'dashboard/composables/useAccount';
import { useEmitter } from 'dashboard/composables/emitter';
import { BUS_EVENTS } from 'shared/constants/busEvents';
import InstagramCommentReplyAllAPI from 'dashboard/api/instagramCommentReplyAll';
import Button from 'dashboard/components-next/button/Button.vue';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import { noteText } from '../../crm/aiAgents/backgroundRuns';
import { AI_SETTINGS_ROUTE, ROUTES } from '../../crm/aiAgents/helpers';
import { formatUsd } from '../../settings/crmAi/helpers';
import { aiProblemText } from '../../googleBusiness/aiProblem';

const props = defineProps({
  inboxId: { type: Number, required: true },
  // To name the inbox of a run that goes on somewhere else.
  inboxes: { type: Array, default: () => [] },
});
const emit = defineEmits(['showForYou']);

const POLL_MS = 5000;
const REFRESH_DELAY = 1000;
const DISMISSED_KEY = 'instagram-reply-all-dismissed';

const { t, locale } = useI18n();
const { accountScopedRoute } = useAccount();

const dialog = ref(null);
const estimate = ref(null);
const run = ref(null);
const error = ref('');
const busy = ref('');
const dismissed = ref(Number(localStorage.getItem(DISMISSED_KEY)) || 0);

const usd = cents => formatUsd(cents, locale.value);
const isRunning = computed(() => run.value?.status === 'running');
const isElsewhere = computed(
  () => Boolean(run.value) && run.value.inbox_id !== props.inboxId
);
const otherName = computed(() =>
  isElsewhere.value
    ? props.inboxes.find(({ id }) => id === run.value.inbox_id)?.label || ''
    : ''
);
// A finished run of another inbox is of that screen.
const isShown = computed(
  () =>
    Boolean(run.value) &&
    (isRunning.value ||
      (!isElsewhere.value && run.value.finished_at !== dismissed.value))
);
const tone = computed(() => {
  if (run.value?.status === 'error') return 'bg-n-ruby-3 text-n-ruby-12';
  if (run.value?.stopped) return 'bg-n-amber-3 text-n-amber-12';
  return 'bg-n-alpha-1 text-n-slate-12';
});
const percent = computed(() =>
  run.value?.total
    ? Math.min(100, Math.floor((run.value.processed / run.value.total) * 100))
    : 0
);
const runText = computed(() => {
  const { answered, processed, total } = run.value;
  if (isRunning.value)
    return otherName.value
      ? t('INSTAGRAM_COMMENTS.REPLY_ALL.RUNNING_IN', {
          name: otherName.value,
          processed,
          total,
        })
      : t('INSTAGRAM_COMMENTS.REPLY_ALL.RUNNING', { processed, total });
  return t('INSTAGRAM_COMMENTS.REPLY_ALL.DONE', { count: answered }, answered);
});
const runNote = computed(() =>
  isRunning.value ? '' : noteText(t, { ...run.value, kind: 'comment_replies' })
);
const canStart = computed(
  () =>
    estimate.value?.count > 0 &&
    !estimate.value.problem &&
    !isRunning.value &&
    !busy.value
);
const problemText = computed(() => {
  const code = estimate.value?.problem;
  if (!code) return '';
  if (code === 'agent_off') return t('INSTAGRAM_COMMENTS.REPLY_ALL.AGENT_OFF');
  if (code === 'send_paused')
    return t('INSTAGRAM_COMMENTS.REPLY_ALL.SEND_PAUSED');
  const text = aiProblemText(t, code);
  // A refused key stays refused here until it is tested or saved again.
  return ['unauthorized', 'payment_required'].includes(code)
    ? `${text} ${t('INSTAGRAM_COMMENTS.REPLY_ALL.RETEST')}`
    : text;
});
// Where the person solves it.
const problemLink = computed(() => {
  const code = estimate.value?.problem;
  if (!code || code === 'send_paused') return null;
  return code === 'agent_off'
    ? {
        to: accountScopedRoute(ROUTES.COMMENT_AGENT),
        label: t('INSTAGRAM_COMMENTS.REPLY_ALL.SET_UP_AGENT'),
      }
    : {
        to: accountScopedRoute(AI_SETTINGS_ROUTE),
        label: t('INSTAGRAM_COMMENTS.REPLY_ALL.AI_SETTINGS'),
      };
});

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
    const { data } = await InstagramCommentReplyAllAPI.get({
      inboxId: props.inboxId,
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
  if (!(await load()))
    error.value = t('INSTAGRAM_COMMENTS.REPLY_ALL.REQUEST_ERROR');
};

const request = async (name, action) => {
  busy.value = name;
  error.value = '';
  try {
    show((await action()).data);
    return true;
  } catch (failure) {
    error.value =
      failure?.response?.data?.error ||
      t('INSTAGRAM_COMMENTS.REPLY_ALL.REQUEST_ERROR');
    return false;
  } finally {
    busy.value = '';
  }
};
const start = async () => {
  if (!canStart.value) return;
  const worked = await request('start', () =>
    InstagramCommentReplyAllAPI.start({
      inboxId: props.inboxId,
      count: estimate.value.count,
    })
  );
  if (!worked) return;
  dialog.value?.close();
  timer = setTimeout(load, POLL_MS);
};
const cancel = async () => {
  const worked = await request('cancel', () =>
    InstagramCommentReplyAllAPI.cancel({ inboxId: props.inboxId })
  );
  if (!worked) useAlert(error.value);
};
const dismiss = () => {
  dismissed.value = run.value.finished_at;
  localStorage.setItem(DISMISSED_KEY, String(dismissed.value));
};

onMounted(load);
// Somebody answered one, on this screen or another.
const loadSoon = useDebounceFn(load, REFRESH_DELAY);
useEmitter(BUS_EVENTS.INSTAGRAM_COMMENTS_UPDATED, data => {
  if (!isGone && data.inbox_id === props.inboxId && run.value) loadSoon();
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
      class="flex flex-col min-w-0 gap-2 px-4 py-3 mx-4 my-3 text-sm sm:mx-6 rounded-xl"
      :class="tone"
      data-testid="reply-all-run"
    >
      <div class="flex items-start justify-between min-w-0 gap-2">
        <div class="flex flex-col items-start min-w-0 gap-1">
          <span class="break-words" data-testid="reply-all-text">
            {{ runText }}
          </span>
          <span v-if="runNote" class="break-words" data-testid="reply-all-note">
            {{ runNote }}
          </span>
          <div
            v-if="!isElsewhere && run.waiting"
            class="flex flex-wrap items-center min-w-0 gap-x-2"
          >
            <span class="break-words" data-testid="reply-all-for-you">
              {{
                t(
                  'INSTAGRAM_COMMENTS.REPLY_ALL.FOR_YOU',
                  { count: run.waiting },
                  run.waiting
                )
              }}
            </span>
            <button
              type="button"
              class="p-0 font-medium underline text-n-blue-11"
              data-testid="reply-all-show-for-you"
              @click="emit('showForYou')"
            >
              {{ t('INSTAGRAM_COMMENTS.REPLY_ALL.SHOW') }}
            </button>
          </div>
          <span class="text-xs break-words">
            {{
              t('INSTAGRAM_COMMENTS.REPLY_ALL.SPENT', {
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
          :label="t('INSTAGRAM_COMMENTS.REPLY_ALL.STOP')"
          :is-loading="busy === 'cancel'"
          :disabled="!!busy"
          data-testid="reply-all-stop"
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
          :aria-label="t('INSTAGRAM_COMMENTS.REPLY_ALL.DISMISS')"
          data-testid="reply-all-dismiss"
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
        :aria-label="t('INSTAGRAM_COMMENTS.REPLY_ALL.TITLE')"
      >
        <div
          class="h-full rounded-full bg-n-blue-9 transition-[width] motion-reduce:transition-none"
          :style="{ width: `${percent}%` }"
        />
      </div>
    </div>

    <Dialog
      ref="dialog"
      :title="t('INSTAGRAM_COMMENTS.REPLY_ALL.TITLE')"
      :description="t('INSTAGRAM_COMMENTS.REPLY_ALL.DESCRIPTION')"
      :confirm-button-label="t('INSTAGRAM_COMMENTS.REPLY_ALL.CONFIRM')"
      :disable-confirm-button="!canStart"
      :is-loading="busy === 'start'"
      overflow-y-auto
      @confirm="start"
    >
      <div
        class="flex flex-col min-w-0 gap-2 text-sm text-n-slate-12"
        aria-live="polite"
        data-testid="reply-all-dialog"
      >
        <span v-if="!estimate && !error" class="flex items-center gap-2">
          <Spinner :size="16" />
          {{ t('INSTAGRAM_COMMENTS.REPLY_ALL.COUNTING') }}
        </span>
        <template v-if="estimate">
          <span class="font-medium break-words" data-testid="reply-all-count">
            {{
              estimate.count
                ? t(
                    'INSTAGRAM_COMMENTS.REPLY_ALL.COUNT',
                    { count: estimate.count },
                    estimate.count
                  )
                : t('INSTAGRAM_COMMENTS.REPLY_ALL.NONE')
            }}
          </span>
          <span
            v-if="estimate.comments > estimate.count"
            class="break-words text-n-slate-11"
            data-testid="reply-all-threads"
          >
            {{
              t('INSTAGRAM_COMMENTS.REPLY_ALL.THREADS', {
                count: estimate.comments,
              })
            }}
          </span>
          <span
            v-if="estimate.left_out"
            class="break-words text-n-slate-11"
            data-testid="reply-all-left-out"
          >
            {{
              t(
                'INSTAGRAM_COMMENTS.REPLY_ALL.LEFT_OUT',
                { count: estimate.left_out },
                estimate.left_out
              )
            }}
          </span>
          <template v-if="estimate.count && estimate.model">
            <span class="break-words" data-testid="reply-all-cost">
              {{
                t('INSTAGRAM_COMMENTS.REPLY_ALL.COST', {
                  cost: usd(estimate.total_cents),
                  model: estimate.model,
                })
              }}
            </span>
            <span class="text-xs break-words text-n-slate-11">
              {{
                t('INSTAGRAM_COMMENTS.REPLY_ALL.CAP', {
                  cap: usd(estimate.cap_cents),
                })
              }}
            </span>
            <span
              v-if="estimate.over_budget"
              class="px-3 py-2 break-words rounded-lg bg-n-amber-3 text-n-amber-12"
              data-testid="reply-all-over-budget"
            >
              {{
                t('INSTAGRAM_COMMENTS.REPLY_ALL.OVER_BUDGET', {
                  amount: usd(estimate.remaining_cents),
                })
              }}
            </span>
          </template>
          <div
            v-if="problemText"
            class="flex flex-col items-start min-w-0 gap-1 px-3 py-2 rounded-lg bg-n-amber-3 text-n-amber-12"
            data-testid="reply-all-problem"
          >
            <span role="alert" class="break-words">{{ problemText }}</span>
            <RouterLink
              v-if="problemLink"
              :to="problemLink.to"
              class="font-medium underline text-n-blue-11"
              data-testid="reply-all-fix"
            >
              {{ problemLink.label }}
            </RouterLink>
          </div>
          <div
            v-if="isRunning"
            class="flex flex-wrap items-center justify-between min-w-0 gap-2"
            data-testid="reply-all-already"
          >
            <span class="flex-1 min-w-0 break-words basis-48">
              {{ t('INSTAGRAM_COMMENTS.REPLY_ALL.ALREADY') }}
            </span>
            <Button
              type="button"
              size="sm"
              variant="faded"
              color="slate"
              class="shrink-0"
              :label="t('INSTAGRAM_COMMENTS.REPLY_ALL.STOP')"
              :is-loading="busy === 'cancel'"
              :disabled="!!busy"
              data-testid="reply-all-already-stop"
              @click="cancel"
            />
          </div>
        </template>
        <span
          v-if="error"
          role="alert"
          class="px-3 py-2 break-words rounded-lg bg-n-ruby-3 text-n-ruby-12"
          data-testid="reply-all-error"
        >
          {{ error }}
        </span>
      </div>
    </Dialog>
  </div>
</template>
