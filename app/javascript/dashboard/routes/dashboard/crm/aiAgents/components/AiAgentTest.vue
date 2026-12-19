<script setup>
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import CrmAiAgentsAPI from 'dashboard/api/crmAiAgents';
import Button from 'dashboard/components-next/button/Button.vue';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import { aiErrorLabel, formatUsd } from '../../../settings/crmAi/helpers';
import { apiErrorMessage } from '../helpers';

// A made-up conversation with the agent. The server asks the AI for real, with
// the key and the credits of the account, but nothing is sent to a customer and
// no action happens: the screen only says what the agent would do.
const props = defineProps({
  agentId: { type: [Number, String], required: true },
  // What is on the form, saved or not.
  config: { type: Object, required: true },
  isPublished: { type: Boolean, default: true },
});

const { t, locale } = useI18n();

const MAX_LENGTH = 2000;
// The server stops offering transfers before this; it only ends a wrong loop.
const MAX_TURNS = 5;

// { role: 'user', content } or { role: 'assistant', content, result }.
const entries = ref([]);
const text = ref('');
const isSending = ref(false);
const errorMessage = ref('');
const answeringId = ref(null);

// After a hand-off the AI goes quiet, as in a real conversation.
const isOver = computed(() =>
  entries.value.some(entry => entry.result?.handoff)
);
const totalCost = computed(() =>
  entries.value.reduce((sum, entry) => sum + (entry.result?.cost_cents || 0), 0)
);
// The limit of the test is the one of the inbox the server used, said after it.
const limitText = computed(() => {
  const limit = entries.value.findLast(entry => entry.result?.reply_limit)
    ?.result.reply_limit;
  if (!limit) return '';
  return limit.inbox_name
    ? t('CRM_AI_AGENTS.TEST.LIMIT_INBOX', {
        count: limit.value,
        name: limit.inbox_name,
      })
    : t('CRM_AI_AGENTS.TEST.LIMIT_DEFAULT', { count: limit.value });
});
const money = cents => formatUsd(cents, locale.value);

const restart = () => {
  entries.value = [];
  answeringId.value = null;
  errorMessage.value = '';
};

const messages = () =>
  entries.value
    .filter(entry => entry.content)
    .map(({ role, content }) => ({ role, content }));

const ask = async (transfers = 0) => {
  const { data } = await CrmAiAgentsAPI.test(props.agentId, {
    messages: messages(),
    config: props.config,
    answering_id: answeringId.value,
    transfers,
  });
  const result = data.payload;
  entries.value.push({
    role: 'assistant',
    content: result.reply || '',
    result,
  });
  if (!result.transfer || transfers >= MAX_TURNS) return;

  answeringId.value = result.transfer.agent_id;
  await ask(transfers + 1);
};

const send = async () => {
  const content = text.value.trim();
  if (!content || isSending.value || isOver.value) return;

  const before = entries.value.length;
  const answeringBefore = answeringId.value;
  isSending.value = true;
  errorMessage.value = '';
  entries.value.push({ role: 'user', content });
  text.value = '';
  try {
    await ask();
  } catch (error) {
    // Nothing was answered: the message goes back to the box.
    entries.value.splice(before);
    answeringId.value = answeringBefore;
    text.value = content;
    errorMessage.value = apiErrorMessage(
      error,
      t('CRM_AI_AGENTS.GENERIC_ERROR')
    );
  } finally {
    isSending.value = false;
  }
};

const ACTION_LABELS = {
  move_card: () => t('CRM_AI_AGENTS.CAPABILITIES.MOVE_CARD'),
  open_case: () => t('CRM_AI_AGENTS.CAPABILITIES.OPEN_CASE'),
  schedule_followup: () => t('CRM_AI_AGENTS.CAPABILITIES.SCHEDULE_FOLLOWUP'),
};
const actionText = ({ action, detail, valid }) => {
  const name = ACTION_LABELS[action]?.() || action;
  return valid
    ? t('CRM_AI_AGENTS.TEST.ACTION', { action: name, detail })
    : t('CRM_AI_AGENTS.TEST.ACTION_INVALID', { action: name });
};

const REASONS = {
  customer_asked: () => t('CRM_AI_AGENTS.REASONS.CUSTOMER_ASKED'),
  requested_by_ai: () => t('CRM_AI_AGENTS.REASONS.REQUESTED_BY_AI'),
  ai_unavailable: () => t('CRM_AI_AGENTS.REASONS.AI_UNAVAILABLE'),
  reply_limit: () => t('CRM_AI_AGENTS.REASONS.REPLY_LIMIT'),
};

const OWN_ERRORS = {
  empty_reply: () => t('CRM_AI_AGENTS.TEST.ERROR_EMPTY'),
  invalid_transfer: () => t('CRM_AI_AGENTS.TEST.ERROR_TRANSFER'),
};
const errorText = code => OWN_ERRORS[code]?.() || aiErrorLabel(t, code);

const usageText = result =>
  t('CRM_AI_AGENTS.TEST.USAGE', {
    model: result.model,
    input: result.input_tokens,
    output: result.output_tokens,
    cost: money(result.cost_cents),
    seconds: new Intl.NumberFormat(locale.value.replace('_', '-'), {
      maximumFractionDigits: 1,
    }).format((result.latency_ms || 0) / 1000),
  });
</script>

<template>
  <section data-testid="ai-agent-test" class="flex flex-col gap-4">
    <div
      class="flex items-start gap-3 px-4 py-3 text-sm rounded-xl bg-n-amber-3 text-n-amber-12"
    >
      <Icon icon="i-lucide-flask-conical" class="mt-0.5 size-4 shrink-0" />
      <div class="flex flex-col min-w-0 gap-1">
        <p class="mb-0">{{ t('CRM_AI_AGENTS.TEST.NOTICE') }}</p>
        <p v-if="!isPublished" data-testid="ai-agent-test-draft" class="mb-0">
          {{ t('CRM_AI_AGENTS.TEST.USING_FORM') }}
        </p>
      </div>
    </div>

    <p
      v-if="!entries.length"
      class="py-6 mb-0 text-sm text-center text-n-slate-11"
    >
      {{ t('CRM_AI_AGENTS.TEST.EMPTY') }}
    </p>
    <ol v-else class="flex flex-col gap-4 m-0 list-none" aria-live="polite">
      <li
        v-for="(entry, index) in entries"
        :key="index"
        data-testid="ai-agent-test-entry"
        class="flex flex-col min-w-0 gap-1"
        :class="entry.role === 'user' ? 'items-end' : 'items-start'"
      >
        <span class="text-xs break-words text-n-slate-11">
          {{
            entry.role === 'user'
              ? t('CRM_AI_AGENTS.TEST.CUSTOMER')
              : entry.result.agent_name
          }}
        </span>
        <p
          v-if="entry.content"
          class="max-w-[90%] px-3 py-2 mb-0 text-sm whitespace-pre-wrap break-words rounded-xl text-n-slate-12"
          :class="entry.role === 'user' ? 'bg-n-blue-3' : 'bg-n-slate-3'"
        >
          {{ entry.content }}
        </p>
        <div
          v-if="entry.result"
          class="flex flex-col max-w-full min-w-0 gap-1 text-sm break-words text-n-slate-12"
        >
          <p
            v-if="entry.result.error"
            data-testid="ai-agent-test-result-error"
            class="mb-0 text-n-ruby-11"
          >
            {{ errorText(entry.result.error) }}
          </p>
          <p
            v-if="entry.result.transfer"
            data-testid="ai-agent-test-transfer"
            class="mb-0"
          >
            {{
              t('CRM_AI_AGENTS.TEST.TRANSFER', {
                name: entry.result.transfer.agent_name,
              })
            }}
            <span
              v-if="entry.result.transfer.summary"
              class="block text-xs text-n-slate-11"
            >
              {{ entry.result.transfer.summary }}
            </span>
          </p>
          <div
            v-if="entry.result.handoff"
            data-testid="ai-agent-test-handoff"
            class="flex flex-col gap-1"
          >
            <p class="mb-0">
              {{
                t('CRM_AI_AGENTS.TEST.HANDOFF', {
                  reason:
                    REASONS[entry.result.handoff.reason]?.() ||
                    entry.result.handoff.reason,
                })
              }}
            </p>
            <p
              v-if="entry.result.handoff.message"
              class="mb-0 text-xs text-n-slate-11"
            >
              {{
                t('CRM_AI_AGENTS.TEST.HANDOFF_MESSAGE', {
                  text: entry.result.handoff.message,
                })
              }}
            </p>
            <p
              v-if="entry.result.handoff.summary"
              class="mb-0 text-xs text-n-slate-11"
            >
              {{
                t('CRM_AI_AGENTS.TEST.HANDOFF_SUMMARY', {
                  text: entry.result.handoff.summary,
                })
              }}
            </p>
          </div>
          <p
            v-for="(action, position) in entry.result.actions"
            :key="position"
            data-testid="ai-agent-test-action"
            class="mb-0"
          >
            {{ actionText(action) }}
          </p>
          <p
            v-if="entry.result.model"
            data-testid="ai-agent-test-usage"
            class="mb-0 text-xs text-n-slate-11"
          >
            {{ usageText(entry.result) }}
          </p>
        </div>
      </li>
    </ol>
    <p
      v-if="isSending"
      role="status"
      class="mb-0 text-sm text-n-slate-11 animate-pulse"
    >
      {{ t('CRM_AI_AGENTS.TEST.WRITING') }}
    </p>
    <p
      v-if="isOver"
      data-testid="ai-agent-test-over"
      class="mb-0 text-sm text-n-slate-11"
    >
      {{ t('CRM_AI_AGENTS.TEST.OVER') }}
    </p>
    <p
      v-if="limitText"
      data-testid="ai-agent-test-limit"
      class="mb-0 text-xs break-words text-n-slate-11"
    >
      {{ limitText }}
    </p>
    <p
      v-if="errorMessage"
      role="alert"
      data-testid="ai-agent-test-error"
      class="mb-0 text-sm break-words text-n-ruby-11"
    >
      {{ errorMessage }}
    </p>

    <form class="flex flex-col gap-2" @submit.prevent="send">
      <textarea
        v-model="text"
        data-testid="ai-agent-test-text"
        rows="3"
        :maxlength="MAX_LENGTH"
        :disabled="isOver"
        :aria-label="t('CRM_AI_AGENTS.TEST.PLACEHOLDER')"
        :placeholder="t('CRM_AI_AGENTS.TEST.PLACEHOLDER')"
        class="w-full px-3 py-2 mb-0 text-sm border rounded-lg bg-n-alpha-black2 border-n-weak text-n-slate-12 focus:outline-none focus:border-n-brand disabled:opacity-50"
        @keydown.enter.exact.prevent="send"
      />
      <div class="flex flex-wrap items-center gap-2">
        <Button
          data-testid="ai-agent-test-send"
          :label="t('CRM_AI_AGENTS.TEST.SEND')"
          size="sm"
          type="submit"
          :is-loading="isSending"
          :disabled="isSending || isOver || !text.trim()"
        />
        <Button
          v-if="entries.length"
          data-testid="ai-agent-test-restart"
          :label="t('CRM_AI_AGENTS.TEST.RESTART')"
          variant="faded"
          color="slate"
          size="sm"
          type="button"
          :disabled="isSending"
          @click="restart"
        />
        <span
          v-if="totalCost"
          data-testid="ai-agent-test-cost"
          class="text-xs text-n-slate-11"
        >
          {{ t('CRM_AI_AGENTS.TEST.TOTAL', { cost: money(totalCost) }) }}
        </span>
      </div>
    </form>
  </section>
</template>
