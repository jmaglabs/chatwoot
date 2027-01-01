<script setup>
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAccount } from 'dashboard/composables/useAccount';
import CrmAiRunsAPI from 'dashboard/api/crmAiRuns';
import Button from 'dashboard/components-next/button/Button.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import { aiErrorLabel, formatUsd } from '../../../settings/crmAi/helpers';
import { formatDate } from '../helpers';
import { toolStepText } from '../tools';
import {
  CODES_TO_EXPLAIN,
  CODES_TO_SOLVE,
  runCodes,
  runLink,
  runStatus,
} from '../runs';

// One run of the AI: how it ended, what happened, what to do and, when asked,
// the steps. The texts come by code, so no customer text is on the screen.
const props = defineProps({ run: { type: Object, required: true } });

const { t, locale } = useI18n();
const { accountScopedRoute } = useAccount();

const SEPARATOR = ' · ';

const isOpen = ref(false);
const isLoading = ref(false);
const hasError = ref(false);
const steps = ref(null);

const status = computed(() => runStatus(props.run));
const statusClass = computed(() => {
  if (props.run.failed) return 'bg-n-ruby-3 text-n-ruby-11';
  if (status.value === 'REPLIED') return 'bg-n-teal-3 text-n-teal-11';
  if (status.value === 'HANDOFF') return 'bg-n-amber-3 text-n-amber-11';
  return 'bg-n-slate-3 text-n-slate-11';
});

const date = value => formatDate(value, locale.value);
const details = computed(() =>
  [
    props.run.inbox_name,
    props.run.agent_name,
    date(props.run.created_at),
  ].filter(Boolean)
);

const codeText = code => {
  const explained = CODES_TO_EXPLAIN.includes(code);
  const known = explained || CODES_TO_SOLVE.includes(code);
  const key = `CRM_AI_RUNS.CODES.${known ? code.toUpperCase() : 'OTHER'}`;
  return {
    code,
    // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
    what: t(`${key}.WHAT`, { code }),
    // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
    todo: explained ? '' : t(`${key}.DO`),
  };
};

const progress = computed(() => {
  if (status.value === 'RUNNING') return t('CRM_AI_RUNS.WORKING');
  const delivery = props.run.delivery;
  if (delivery?.status === 'queued') {
    return t('CRM_AI_RUNS.QUEUED', { date: date(delivery.scheduled_at) });
  }
  if (delivery?.status !== 'sent') return '';
  return props.run.outcome === 'handoff'
    ? t('CRM_AI_RUNS.HANDOFF_SENT')
    : t('CRM_AI_RUNS.SENT');
});

const reasons = computed(() => runCodes(props.run).map(codeText));

const link = computed(() => {
  const found = runLink(props.run);
  return (
    found && {
      key: found.key,
      to: accountScopedRoute(found.name, found.params),
    }
  );
});
const conversationRoute = computed(() =>
  accountScopedRoute('inbox_conversation', {
    conversation_id: props.run.conversation_id,
  })
);

const money = cents => formatUsd(cents, locale.value);
const seconds = ms =>
  new Intl.NumberFormat(locale.value.replace('_', '-'), {
    maximumFractionDigits: 1,
  }).format((ms || 0) / 1000);

// Why an answer went in text instead of audio (Respostas em áudio); the codes
// of the voice service come as voice_<code>.
const VOICE_REASONS = [
  'channel_no_audio',
  'no_voice',
  'only_link',
  'too_long',
  'upload_failed',
  'provider_missing',
  'disabled',
  'over_budget',
  'no_key',
  'invalid_key',
  'no_credits',
  'rate_limited',
  'timeout',
  'unavailable',
  'bad_answer',
  'audio_format',
];
const voiceReason = reason => {
  const plain = String(reason).replace(/^voice_/, '');
  return VOICE_REASONS.includes(plain)
    ? // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
      t(`CRM_AI_RUNS.VOICE_REASONS.${plain.toUpperCase()}`)
    : t('CRM_AI_RUNS.VOICE_REASONS.OTHER', { code: reason });
};

const STEP_TEXTS = {
  // Old runs have no `files` and no `agent`.
  context: step =>
    [
      step.agent
        ? t('CRM_AI_RUNS.STEPS.CONTEXT_BY', step)
        : t('CRM_AI_RUNS.STEPS.CONTEXT', step),
      step.company ? t('CRM_AI_RUNS.STEPS.CONTEXT_COMPANY', step) : '',
      step.files ? t('CRM_AI_RUNS.STEPS.CONTEXT_FILES', step) : '',
      step.conversations
        ? t('CRM_AI_RUNS.STEPS.CONTEXT_CONVERSATIONS', step)
        : '',
    ]
      .filter(Boolean)
      .join(' '),
  model: step =>
    step.error
      ? t('CRM_AI_RUNS.STEPS.MODEL_ERROR', {
          agent: step.agent,
          error: aiErrorLabel(t, step.error),
        })
      : t('CRM_AI_RUNS.STEPS.MODEL', { agent: step.agent }),
  // Which agent the router chose and why; the router writes nothing.
  router: step => {
    const values = {
      router: step.router,
      agent: step.agent,
      intent: step.intent,
      confidence: step.confidence,
      error: aiErrorLabel(t, step.error),
    };
    // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
    return t(`CRM_AI_RUNS.ROUTER.${step.reason.toUpperCase()}`, values);
  },
  // The card went to the destination stage of the intent.
  destination: step =>
    // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
    t(`CRM_AI_RUNS.DESTINATION.${step.result.toUpperCase()}`, {
      stage: step.stage,
    }),
  audio: step =>
    step.error
      ? t('CRM_AI_RUNS.STEPS.AUDIO_ERROR', {
          agent: step.agent,
          error: aiErrorLabel(t, step.error),
        })
      : t('CRM_AI_RUNS.STEPS.AUDIO', { agent: step.agent }),
  voice: step =>
    step.reason
      ? t('CRM_AI_RUNS.STEPS.VOICE_TEXT', {
          agent: step.agent,
          reason: voiceReason(step.reason),
        })
      : t('CRM_AI_RUNS.STEPS.VOICE', { agent: step.agent }),
  transfer: step => t('CRM_AI_RUNS.STEPS.TRANSFER', step),
  // Who asked which colleague; never what was asked or answered.
  consult: step =>
    step.error
      ? t('CRM_AI_RUNS.STEPS.CONSULT_ERROR', {
          agent: step.agent,
          to: step.to,
          error: aiErrorLabel(t, step.error),
        })
      : t('CRM_AI_RUNS.STEPS.CONSULT', step),
  handoff: step =>
    t('CRM_AI_RUNS.STEPS.HANDOFF', {
      agent: step.agent,
      // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
      reason: t(`CRM_AI_AGENTS.REASONS.${step.reason.toUpperCase()}`),
    }),
  reply: step => t('CRM_AI_RUNS.STEPS.REPLY', { agent: step.agent || '' }),
  not_used: () => t('CRM_AI_RUNS.STEPS.NOT_USED'),
  closed: step =>
    step.notice
      ? t('CRM_AI_RUNS.STEPS.CLOSED_NOTICE', { agent: step.agent })
      : t('CRM_AI_RUNS.STEPS.CLOSED', { agent: step.agent }),
  action: step =>
    // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
    t(`CRM_AI_RUNS.ACTIONS.${step.result.toUpperCase()}`, {
      detail: step.detail || '',
    }),
  // A tool of another system: only its name, status and time, never the data.
  tool: step => toolStepText(t, step),
};
const stepText = step => STEP_TEXTS[step.type]?.(step) || step.type;
const usageText = step => {
  const usage = {
    model: step.model,
    input: step.input_tokens,
    output: step.output_tokens,
    cost: money(step.cost_cents),
    seconds: seconds(step.latency_ms),
  };
  // Audio is charged by the minute at some providers, a voice by character.
  if (step.type === 'audio') return t('CRM_AI_RUNS.STEPS.AUDIO_USAGE', usage);
  if (step.type === 'voice') return t('CRM_AI_RUNS.STEPS.VOICE_USAGE', usage);
  return t('CRM_AI_RUNS.STEPS.USAGE', usage);
};

const toggle = async () => {
  isOpen.value = !isOpen.value;
  if (!isOpen.value || isLoading.value) return;

  isLoading.value = true;
  hasError.value = false;
  try {
    const { data } = await CrmAiRunsAPI.show(props.run.id);
    steps.value = data.payload.steps;
  } catch (error) {
    hasError.value = true;
  } finally {
    isLoading.value = false;
  }
};
</script>

<template>
  <li data-testid="ai-run" class="flex flex-col min-w-0 gap-2 px-4 py-4">
    <div class="flex flex-wrap items-center gap-2">
      <span
        data-testid="ai-run-status"
        class="max-w-full px-2 py-0.5 text-xs font-medium break-words rounded-md"
        :class="statusClass"
      >
        <!-- eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys -->
        {{ t(`CRM_AI_RUNS.STATUS.${status}`) }}
      </span>
      <span
        v-if="run.kind === 'case_reply'"
        class="max-w-full px-2 py-0.5 text-xs font-medium break-words rounded-md bg-n-slate-3 text-n-slate-11"
      >
        {{ t('CRM_AI_RUNS.CASE_REPLY') }}
      </span>
      <span
        v-else-if="run.kind === 'guidance'"
        class="max-w-full px-2 py-0.5 text-xs font-medium break-words rounded-md bg-n-slate-3 text-n-slate-11"
      >
        {{ t('CRM_AI_RUNS.GUIDANCE') }}
      </span>
    </div>
    <div class="flex flex-col min-w-0">
      <h3 class="mb-0 text-sm font-medium break-words text-n-slate-12">
        {{ run.contact_name || t('CRM_AI_RUNS.NO_CONTACT') }}
      </h3>
      <p class="mb-0 text-xs break-words text-n-slate-11">
        {{ details.join(SEPARATOR) }}
      </p>
    </div>

    <p
      v-if="progress"
      data-testid="ai-run-progress"
      class="mb-0 text-sm break-words text-n-slate-12"
    >
      {{ progress }}
    </p>
    <div
      v-for="reason in reasons"
      :key="reason.code"
      data-testid="ai-run-reason"
      class="flex flex-col min-w-0 gap-1 text-sm break-words text-n-slate-12"
    >
      <p class="mb-0">{{ reason.what }}</p>
      <p v-if="reason.todo" data-testid="ai-run-todo" class="mb-0">
        <span class="font-medium">{{ t('CRM_AI_RUNS.TODO') }}</span>
        {{ reason.todo }}
      </p>
    </div>
    <p
      v-if="run.delivery?.channel_error"
      data-testid="ai-run-channel-error"
      class="mb-0 text-xs break-words text-n-slate-11"
    >
      {{
        t('CRM_AI_RUNS.CHANNEL_ERROR', { error: run.delivery.channel_error })
      }}
    </p>

    <div class="flex flex-wrap items-center gap-x-4 gap-y-2">
      <RouterLink
        :to="conversationRoute"
        data-testid="ai-run-conversation"
        class="text-sm font-medium break-words text-n-blue-11 hover:underline"
      >
        {{ t('CRM_AI_RUNS.CONVERSATION', { id: run.conversation_id }) }}
      </RouterLink>
      <RouterLink
        v-if="link"
        :to="link.to"
        data-testid="ai-run-link"
        class="text-sm font-medium break-words text-n-blue-11 hover:underline"
      >
        <!-- eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys -->
        {{ t(`CRM_AI_RUNS.LINKS.${link.key}`) }}
      </RouterLink>
      <Button
        data-testid="ai-run-toggle"
        :label="isOpen ? t('CRM_AI_RUNS.HIDE') : t('CRM_AI_RUNS.DETAILS')"
        :aria-expanded="isOpen"
        variant="link"
        color="slate"
        size="sm"
        type="button"
        @click="toggle"
      />
    </div>

    <section
      v-if="isOpen"
      data-testid="ai-run-steps"
      :aria-label="t('CRM_AI_RUNS.STEPS.TITLE')"
      class="flex flex-col min-w-0 gap-2 p-3 text-sm break-words rounded-lg bg-n-alpha-2 text-n-slate-12"
    >
      <Spinner v-if="isLoading" />
      <p v-else-if="hasError" role="alert" class="mb-0 text-n-ruby-11">
        {{ t('CRM_AI_RUNS.STEPS.ERROR') }}
      </p>
      <p v-else-if="!steps?.length" class="mb-0 text-n-slate-11">
        {{ t('CRM_AI_RUNS.STEPS.EMPTY') }}
      </p>
      <template v-else>
        <ol class="flex flex-col min-w-0 gap-2 pl-5 m-0 list-decimal">
          <li
            v-for="(step, index) in steps"
            :key="index"
            data-testid="ai-run-step"
            class="min-w-0"
          >
            {{ stepText(step) }}
            <span
              v-if="
                ['model', 'audio', 'router', 'voice', 'consult'].includes(
                  step.type
                ) && step.model
              "
              class="block text-xs text-n-slate-11"
            >
              {{ usageText(step) }}
            </span>
          </li>
        </ol>
        <p
          v-if="run.cost_cents"
          data-testid="ai-run-cost"
          class="mb-0 text-xs text-n-slate-11"
        >
          {{ t('CRM_AI_RUNS.STEPS.TOTAL', { cost: money(run.cost_cents) }) }}
        </p>
      </template>
    </section>
  </li>
</template>
