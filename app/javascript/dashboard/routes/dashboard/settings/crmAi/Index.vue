<script setup>
import { computed, onMounted, reactive, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import CrmAiAPI from 'dashboard/api/crmAi';
import Input from 'dashboard/components-next/input/Input.vue';
import NextButton from 'dashboard/components-next/button/Button.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import {
  aiErrorLabel,
  centsToInput,
  formatUsd,
  localeTag,
  parseUsdToCents,
  providerName,
  usageLevel,
  voiceErrorLabel,
  webSearchErrorLabel,
} from './helpers';

// Costs and usage of the account AI (Agente de IA > Custos e uso): spending, the
// optional monthly limit and alert (set by the account admin; the cost is on
// the account's own API key, so no limit means no block), and recent calls.
// The key itself is in Settings > Inteligência artificial.
const { t, locale } = useI18n();
// Literal keys (no dynamic i18n keys); unknown codes show as they come.
const FEATURE_LABELS = {
  agent: () => t('CRM_AI.FEATURES.AGENT'),
  agent_consult: () => t('CRM_AI.FEATURES.AGENT_CONSULT'),
  agent_work: () => t('CRM_AI.FEATURES.AGENT_WORK'),
  router: () => t('CRM_AI.FEATURES.ROUTER'),
  reply_suggestion: () => t('CRM_AI.FEATURES.REPLY_SUGGESTION'),
  comment_reply: () => t('CRM_AI.FEATURES.COMMENT_REPLY'),
  classify_reply: () => t('CRM_AI.FEATURES.CLASSIFY_REPLY'),
  audio_transcription: () => t('CRM_AI.FEATURES.AUDIO_TRANSCRIPTION'),
  self_learning: () => t('CRM_AI.FEATURES.SELF_LEARNING'),
  instruction_coach: () => t('CRM_AI.FEATURES.INSTRUCTION_COACH'),
  faq_answer: () => t('CRM_AI.FEATURES.FAQ_ANSWER'),
  setup_assistant: () => t('CRM_AI.FEATURES.SETUP_ASSISTANT'),
  web_search: () => t('CRM_AI.FEATURES.WEB_SEARCH'),
  daily_audit: () => t('CRM_AI.FEATURES.DAILY_AUDIT'),
  voice_call: () => t('CRM_AI.FEATURES.VOICE_CALL'),
  voice_call_test: () => t('CRM_AI.FEATURES.VOICE_CALL_TEST'),
  voice_reply: () => t('CRM_AI.FEATURES.VOICE_REPLY'),
  voice_sample: () => t('CRM_AI.FEATURES.VOICE_SAMPLE'),
  ai_team: () => t('CRM_AI.FEATURES.AI_TEAM'),
  voice_talk: () => t('CRM_AI.FEATURES.VOICE_TALK'),
  image_creation: () => t('CRM_AI.FEATURES.IMAGE_CREATION'),
  video_creation: () => t('CRM_AI.FEATURES.VIDEO_CREATION'),
  google_review_reply: () => t('CRM_AI.FEATURES.GOOGLE_REVIEW_REPLY'),
  contact_memory: () => t('CRM_AI.FEATURES.CONTACT_MEMORY'),
  knowledge_check: () => t('CRM_AI.FEATURES.KNOWLEDGE_CHECK'),
  evaluation_coach: () => t('CRM_AI.FEATURES.EVALUATION_COACH'),
  knowledge_organization: () => t('CRM_AI.FEATURES.KNOWLEDGE_ORGANIZATION'),
};
const STATUS_LABELS = {
  pending: () => t('CRM_AI.USAGE.STATUS.PENDING'),
  ok: () => t('CRM_AI.USAGE.STATUS.OK'),
  error: () => t('CRM_AI.USAGE.STATUS.ERROR'),
  blocked_budget: () => t('CRM_AI.USAGE.STATUS.BLOCKED_BUDGET'),
  blocked_disabled: () => t('CRM_AI.USAGE.STATUS.BLOCKED_DISABLED'),
  blocked_provider: () => t('CRM_AI.USAGE.STATUS.BLOCKED_PROVIDER'),
};
// Red only for failures. Blocked calls are neutral: nothing went wrong.
const STATUS_CLASSES = {
  ok: 'bg-n-teal-3 text-n-teal-11',
  error: 'bg-n-ruby-3 text-n-ruby-11',
  blocked: 'bg-n-slate-3 text-n-slate-11',
};
const BAR_CLASSES = {
  ok: 'bg-n-teal-9',
  alert: 'bg-n-amber-9',
  over: 'bg-n-ruby-9',
  none: 'bg-n-slate-6',
};

const isLoading = ref(true);
const loadFailed = ref(false);
const isSaving = ref(false);
const saveError = ref('');
const usage = ref({});
const savedThreshold = ref(80);

const form = reactive({
  budget: '',
  threshold: '80',
});

const applySettings = data => {
  const settings = data?.settings || {};
  savedThreshold.value = Number(settings.alert_threshold_percent ?? 80);
  form.budget = centsToInput(settings.monthly_budget_cents, locale.value);
  form.threshold = String(settings.alert_threshold_percent ?? 80);
  usage.value = data?.usage || {};
};

// Empty limit = no limit (null). Zero or text that is not money is invalid.
const budgetCents = computed(() => parseUsdToCents(form.budget));
const thresholdValue = computed(() => Number(form.threshold));

const validationError = computed(() => {
  if (Number.isNaN(budgetCents.value) || budgetCents.value === 0) {
    return t('CRM_AI.VALIDATION.BUDGET');
  }
  if (
    !Number.isInteger(thresholdValue.value) ||
    thresholdValue.value < 1 ||
    thresholdValue.value > 100
  ) {
    return t('CRM_AI.VALIDATION.THRESHOLD');
  }
  return '';
});

const payload = () => ({
  monthly_budget_cents: budgetCents.value,
  alert_threshold_percent: thresholdValue.value,
});

// Usage card
const percent = computed(() => usage.value.percent_used ?? null);
const level = computed(() => usageLevel(percent.value, savedThreshold.value));
const barWidth = computed(() => `${Math.min(percent.value || 0, 100)}%`);
const hasBudget = computed(
  () => usage.value.budget_cents !== null && usage.value.budget_cents > 0
);
const money = cents => formatUsd(cents, locale.value);
const featureLabel = feature => FEATURE_LABELS[feature]?.() || feature;

const loadSettings = async () => {
  isLoading.value = true;
  loadFailed.value = false;
  try {
    const { data } = await CrmAiAPI.getSettings();
    applySettings(data);
  } catch (_) {
    loadFailed.value = true;
  } finally {
    isLoading.value = false;
  }
};

const save = async () => {
  if (isSaving.value) return;
  saveError.value = '';
  if (validationError.value) {
    saveError.value = validationError.value;
    return;
  }
  isSaving.value = true;
  try {
    const { data } = await CrmAiAPI.updateSettings(payload());
    applySettings(data);
    useAlert(t('CRM_AI.SAVED'));
  } catch (error) {
    saveError.value = error?.response?.data?.message || t('CRM_AI.SAVE_ERROR');
  } finally {
    isSaving.value = false;
  }
};

// Recent usage
const rows = ref([]);
const nextPage = ref(null);
const isUsageLoading = ref(false);
const usageFailed = ref(false);

const loadUsages = async ({ append = false } = {}) => {
  isUsageLoading.value = true;
  usageFailed.value = false;
  const params = append && nextPage.value ? { page: nextPage.value } : {};
  try {
    const { data } = await CrmAiAPI.getUsages(params);
    const payloadRows = data?.payload || [];
    rows.value = append ? [...rows.value, ...payloadRows] : payloadRows;
    nextPage.value = data?.meta?.next_page || null;
  } catch (_) {
    usageFailed.value = true;
  } finally {
    isUsageLoading.value = false;
  }
};

const statusKind = status => {
  if (status === 'ok') return 'ok';
  if (status === 'error') return 'error';
  return 'blocked';
};
const statusLabel = status => STATUS_LABELS[status]?.() || status;
// A web search has its own codes, the service in place of the model and no tokens.
// An audio reply shows the voice service with its model and the characters read.
const isWeb = row => row.feature === 'web_search';
const isVoice = row => ['voice_reply', 'voice_sample'].includes(row.feature);
const errorLabel = row => {
  if (isWeb(row)) return webSearchErrorLabel(t, row.error_code);
  if (isVoice(row)) return voiceErrorLabel(t, row.error_code);
  return aiErrorLabel(t, row.error_code);
};
const modelText = row => {
  if (isWeb(row)) return providerName(row.provider) || '—';
  if (isVoice(row) && row.provider) {
    return [providerName(row.provider), row.model].filter(Boolean).join(' · ');
  }
  return row.model || '—';
};
const dateFormatter = computed(
  () =>
    new Intl.DateTimeFormat(localeTag(locale.value), {
      dateStyle: 'short',
      timeStyle: 'short',
    })
);
const rowTime = row => {
  const date = new Date(row.created_at);
  return Number.isNaN(date.getTime()) ? '' : dateFormatter.value.format(date);
};

onMounted(() => {
  loadSettings();
  loadUsages();
});
</script>

<template>
  <div data-testid="crm-ai-costs">
    <div class="flex flex-col gap-6 pb-10">
      <div
        v-if="isLoading"
        class="flex items-center gap-2 text-n-slate-11 text-body-main"
        data-testid="ai-loading"
      >
        <Spinner />
        {{ t('CRM_AI.LOADING') }}
      </div>

      <div
        v-else-if="loadFailed"
        role="alert"
        class="flex items-center justify-between gap-3 rounded-xl bg-n-ruby-3 text-n-ruby-11 px-4 py-3 text-body-main"
      >
        <span>{{ t('CRM_AI.LOAD_ERROR') }}</span>
        <NextButton
          data-testid="ai-retry"
          :label="t('CRM_AI.RETRY')"
          slate
          faded
          sm
          @click="loadSettings"
        />
      </div>

      <template v-else>
        <section
          class="flex flex-col gap-3 rounded-xl outline outline-1 -outline-offset-1 outline-n-weak p-4"
          data-testid="ai-usage-card"
        >
          <div class="flex items-start justify-between gap-3">
            <h3 class="text-heading-3 text-n-slate-12 mb-0">
              {{ t('CRM_AI.USAGE_CARD.TITLE') }}
            </h3>
            <span
              v-if="hasBudget"
              class="text-label-small text-n-slate-11"
              data-testid="ai-usage-percent"
            >
              {{ t('CRM_AI.USAGE_CARD.PERCENT', { percent: percent ?? 0 }) }}
            </span>
          </div>
          <p
            class="text-body-main text-n-slate-12 mb-0"
            data-testid="ai-usage-spent"
          >
            <template v-if="hasBudget">
              {{
                t('CRM_AI.USAGE_CARD.SPENT_OF', {
                  spent: money(usage.spent_cents),
                  budget: money(usage.budget_cents),
                })
              }}
            </template>
            <template v-else>
              {{
                t('CRM_AI.USAGE_CARD.SPENT_NO_BUDGET', {
                  spent: money(usage.spent_cents),
                })
              }}
            </template>
          </p>
          <div
            v-if="hasBudget"
            class="h-2 w-full rounded-full bg-n-alpha-2 overflow-hidden"
            role="progressbar"
            :aria-valuenow="Math.min(percent || 0, 100)"
            aria-valuemin="0"
            aria-valuemax="100"
          >
            <div
              class="h-full rounded-full transition-all"
              :class="BAR_CLASSES[level]"
              :style="{ width: barWidth }"
              :data-level="level"
              data-testid="ai-usage-bar"
            />
          </div>
          <p
            v-if="hasBudget && level === 'over'"
            class="text-label-small text-n-ruby-11 mb-0"
            data-testid="ai-usage-over"
          >
            {{ t('CRM_AI.USAGE_CARD.OVER') }}
          </p>
          <p
            v-else-if="!hasBudget"
            class="text-label-small text-n-slate-11 mb-0"
          >
            {{ t('CRM_AI.USAGE_CARD.NO_BUDGET') }}
          </p>
          <ul
            v-if="usage.features && usage.features.length"
            class="flex flex-col gap-1 mb-0 list-none ps-0"
            data-testid="ai-usage-features"
          >
            <li
              v-for="item in usage.features"
              :key="item.feature"
              class="flex items-center justify-between gap-3 text-label-small text-n-slate-11"
            >
              <span>{{ featureLabel(item.feature) }}</span>
              <span>
                {{
                  t('CRM_AI.USAGE_CARD.FEATURE_LINE', {
                    calls: item.calls,
                    cost: money(item.cost_cents),
                  })
                }}
              </span>
            </li>
          </ul>
        </section>

        <form
          class="flex flex-col gap-4"
          data-testid="ai-form"
          @submit.prevent="save"
        >
          <section
            class="flex flex-col gap-4 rounded-xl outline outline-1 -outline-offset-1 outline-n-weak p-4"
          >
            <h3 class="text-heading-3 text-n-slate-12 mb-0 break-words">
              {{ t('CRM_AI.FORM.BUDGET_TITLE') }}
            </h3>
            <div class="grid grid-cols-1 sm:grid-cols-2 gap-3">
              <div class="flex flex-col gap-1 min-w-0">
                <Input
                  v-model="form.budget"
                  data-testid="ai-budget"
                  inputmode="decimal"
                  :label="t('CRM_AI.FORM.BUDGET')"
                  :placeholder="t('CRM_AI.FORM.BUDGET_PLACEHOLDER')"
                />
                <p class="text-label-small text-n-slate-11 mb-0 break-words">
                  {{ t('CRM_AI.FORM.BUDGET_HELP') }}
                </p>
              </div>
              <div class="flex flex-col gap-1 min-w-0">
                <Input
                  v-model="form.threshold"
                  type="number"
                  min="1"
                  max="100"
                  data-testid="ai-threshold"
                  :label="t('CRM_AI.FORM.THRESHOLD')"
                />
                <p class="text-label-small text-n-slate-11 mb-0 break-words">
                  {{ t('CRM_AI.FORM.THRESHOLD_HELP') }}
                </p>
              </div>
            </div>
          </section>

          <div
            v-if="saveError"
            role="alert"
            class="rounded-xl bg-n-ruby-3 text-n-ruby-11 px-4 py-3 text-body-main"
            data-testid="ai-save-error"
          >
            {{ saveError }}
          </div>
          <div>
            <NextButton
              type="submit"
              data-testid="ai-save"
              :label="t('CRM_AI.SAVE')"
              :is-loading="isSaving"
              :disabled="isSaving"
            />
          </div>
        </form>
      </template>

      <section class="flex flex-col gap-3" data-testid="ai-usages">
        <div class="flex items-start justify-between gap-3">
          <div class="flex flex-col min-w-0 gap-1">
            <h3 class="text-heading-3 text-n-slate-12 mb-0">
              {{ t('CRM_AI.USAGE.TITLE') }}
            </h3>
            <p class="text-label-small text-n-slate-11 mb-0">
              {{ t('CRM_AI.USAGE.DESCRIPTION') }}
            </p>
          </div>
          <NextButton
            data-testid="ai-usages-refresh"
            :label="t('CRM_AI.USAGE.REFRESH')"
            icon="i-lucide-refresh-cw"
            slate
            faded
            sm
            class="shrink-0"
            :disabled="isUsageLoading"
            @click="loadUsages()"
          />
        </div>

        <p
          v-if="usageFailed"
          role="alert"
          class="text-body-main text-n-ruby-11 mb-0"
          data-testid="ai-usages-error"
        >
          {{ t('CRM_AI.USAGE.ERROR') }}
        </p>
        <p
          v-else-if="!rows.length && !isUsageLoading"
          class="text-body-main text-n-slate-11 mb-0"
          data-testid="ai-usages-empty"
        >
          {{ t('CRM_AI.USAGE.EMPTY') }}
        </p>

        <div
          v-if="rows.length"
          class="overflow-x-auto rounded-xl outline outline-1 -outline-offset-1 outline-n-weak"
        >
          <table class="w-full text-left text-body-main">
            <thead class="text-label-small text-n-slate-11">
              <tr>
                <th class="px-3 py-2 font-medium">
                  {{ t('CRM_AI.USAGE.COLUMNS.TIME') }}
                </th>
                <th class="px-3 py-2 font-medium">
                  {{ t('CRM_AI.USAGE.COLUMNS.FEATURE') }}
                </th>
                <th class="px-3 py-2 font-medium">
                  {{ t('CRM_AI.USAGE.COLUMNS.STATUS') }}
                </th>
                <th class="px-3 py-2 font-medium">
                  {{ t('CRM_AI.USAGE.COLUMNS.MODEL') }}
                </th>
                <th class="px-3 py-2 font-medium">
                  {{ t('CRM_AI.USAGE.COLUMNS.TOKENS') }}
                </th>
                <th class="px-3 py-2 font-medium">
                  {{ t('CRM_AI.USAGE.COLUMNS.COST') }}
                </th>
                <th class="px-3 py-2 font-medium">
                  {{ t('CRM_AI.USAGE.COLUMNS.CONVERSATION') }}
                </th>
              </tr>
            </thead>
            <tbody>
              <tr
                v-for="row in rows"
                :key="row.id"
                class="border-t border-n-weak align-top"
                data-testid="ai-usage-row"
              >
                <td class="px-3 py-2 text-n-slate-11 whitespace-nowrap">
                  {{ rowTime(row) }}
                </td>
                <td class="px-3 py-2 text-n-slate-12 whitespace-nowrap">
                  {{ featureLabel(row.feature) }}
                </td>
                <td class="px-3 py-2">
                  <span
                    class="inline-flex rounded-md px-2 py-0.5 text-label-small whitespace-nowrap"
                    :class="STATUS_CLASSES[statusKind(row.status)]"
                    :data-status="row.status"
                    data-testid="ai-usage-status"
                  >
                    {{ statusLabel(row.status) }}
                  </span>
                  <p
                    v-if="row.error_code"
                    class="text-label-small mb-0"
                    :class="
                      row.status === 'error'
                        ? 'text-n-ruby-11'
                        : 'text-n-slate-11'
                    "
                    data-testid="ai-usage-error-code"
                  >
                    {{ errorLabel(row) }}
                  </p>
                </td>
                <td class="px-3 py-2 text-n-slate-11 whitespace-nowrap">
                  {{ modelText(row) }}
                </td>
                <td class="px-3 py-2 text-n-slate-11 whitespace-nowrap">
                  <template v-if="isWeb(row)">—</template>
                  <template v-else-if="isVoice(row)">
                    {{
                      t('CRM_AI.USAGE.CHARACTERS', { count: row.input_tokens })
                    }}
                  </template>
                  <template v-else>
                    {{
                      t('CRM_AI.USAGE.TOKENS', {
                        input: row.input_tokens,
                        output: row.output_tokens,
                      })
                    }}
                  </template>
                </td>
                <td class="px-3 py-2 text-n-slate-11 whitespace-nowrap">
                  {{ money(row.cost_cents) }}
                </td>
                <td class="px-3 py-2 text-n-slate-12 whitespace-nowrap">
                  <template v-if="row.conversation_id">
                    {{ `#${row.conversation_id}` }}
                  </template>
                </td>
              </tr>
            </tbody>
          </table>
        </div>

        <div v-if="nextPage">
          <NextButton
            data-testid="ai-usages-load-more"
            :label="t('CRM_AI.USAGE.LOAD_MORE')"
            slate
            faded
            sm
            :is-loading="isUsageLoading"
            :disabled="isUsageLoading"
            @click="loadUsages({ append: true })"
          />
        </div>
      </section>
    </div>
  </div>
</template>
