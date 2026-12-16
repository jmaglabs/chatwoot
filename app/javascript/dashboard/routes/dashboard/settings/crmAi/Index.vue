<script setup>
import { computed, onMounted, reactive, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import CrmAiAPI from 'dashboard/api/crmAi';
import Input from 'dashboard/components-next/input/Input.vue';
import Select from 'dashboard/components-next/select/Select.vue';
import Switch from 'dashboard/components-next/switch/Switch.vue';
import NextButton from 'dashboard/components-next/button/Button.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import SettingsLayout from '../SettingsLayout.vue';
import BaseSettingsHeader from '../components/BaseSettingsHeader.vue';
import {
  centsToInput,
  formatCents,
  localeTag,
  parseMoneyToCents,
  usageLevel,
} from './helpers';

const { t, locale } = useI18n();

const PROVIDER_NAMES = {
  openai: 'OpenAI',
  anthropic: 'Anthropic',
  gemini: 'Gemini',
};
// Literal keys (no dynamic i18n keys); unknown codes show as they come.
const FEATURE_LABELS = {
  agent: () => t('CRM_AI.FEATURES.AGENT'),
  router: () => t('CRM_AI.FEATURES.ROUTER'),
  reply_suggestion: () => t('CRM_AI.FEATURES.REPLY_SUGGESTION'),
  classify_reply: () => t('CRM_AI.FEATURES.CLASSIFY_REPLY'),
};
const STATUS_LABELS = {
  pending: () => t('CRM_AI.USAGE.STATUS.PENDING'),
  ok: () => t('CRM_AI.USAGE.STATUS.OK'),
  error: () => t('CRM_AI.USAGE.STATUS.ERROR'),
  blocked_budget: () => t('CRM_AI.USAGE.STATUS.BLOCKED_BUDGET'),
  blocked_disabled: () => t('CRM_AI.USAGE.STATUS.BLOCKED_DISABLED'),
  blocked_provider: () => t('CRM_AI.USAGE.STATUS.BLOCKED_PROVIDER'),
};
const ERROR_LABELS = {
  rate_limited: () => t('CRM_AI.USAGE.ERROR_CODE.RATE_LIMITED'),
  unauthorized: () => t('CRM_AI.USAGE.ERROR_CODE.UNAUTHORIZED'),
  payment_required: () => t('CRM_AI.USAGE.ERROR_CODE.PAYMENT_REQUIRED'),
  context_too_long: () => t('CRM_AI.USAGE.ERROR_CODE.CONTEXT_TOO_LONG'),
  content_filtered: () => t('CRM_AI.USAGE.ERROR_CODE.CONTENT_FILTERED'),
  provider_unavailable: () => t('CRM_AI.USAGE.ERROR_CODE.PROVIDER_UNAVAILABLE'),
  bad_request: () => t('CRM_AI.USAGE.ERROR_CODE.BAD_REQUEST'),
  model_not_found: () => t('CRM_AI.USAGE.ERROR_CODE.MODEL_NOT_FOUND'),
  configuration: () => t('CRM_AI.USAGE.ERROR_CODE.CONFIGURATION'),
  timeout: () => t('CRM_AI.USAGE.ERROR_CODE.TIMEOUT'),
  connection_failed: () => t('CRM_AI.USAGE.ERROR_CODE.CONNECTION_FAILED'),
  no_budget: () => t('CRM_AI.USAGE.ERROR_CODE.NO_BUDGET'),
  over_budget: () => t('CRM_AI.USAGE.ERROR_CODE.OVER_BUDGET'),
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
const providerStatus = ref({ configured: true, providers: [] });

const form = reactive({
  enabled: false,
  budget: '',
  threshold: '80',
  provider: '',
  model: '',
});

const applySettings = data => {
  const settings = data?.settings || {};
  form.enabled = !!settings.enabled;
  form.budget = centsToInput(settings.monthly_budget_cents, locale.value);
  form.threshold = String(settings.alert_threshold_percent ?? 80);
  savedThreshold.value = Number(settings.alert_threshold_percent ?? 80);
  form.provider = settings.provider || '';
  form.model = settings.model || '';
  usage.value = data?.usage || {};
  providerStatus.value = data?.provider_status || {
    configured: false,
    providers: [],
  };
};

const budgetCents = computed(() => parseMoneyToCents(form.budget));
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

const providerOptions = computed(() => [
  { value: '', label: t('CRM_AI.FORM.DEFAULT_OPTION') },
  ...(providerStatus.value.providers || []).map(provider => ({
    value: provider.id,
    label: PROVIDER_NAMES[provider.id] || provider.id,
  })),
]);

// Models of the chosen provider, or of the Super Admin default when empty.
const modelOptions = computed(() => {
  const providerId = form.provider || providerStatus.value.default_provider;
  const provider = (providerStatus.value.providers || []).find(
    item => item.id === providerId
  );
  const models = [...(provider?.models || [])];
  if (form.model && !models.includes(form.model)) models.unshift(form.model);
  return [
    { value: '', label: t('CRM_AI.FORM.DEFAULT_OPTION') },
    ...models.map(model => ({ value: model, label: model })),
  ];
});

// A model only makes sense for its provider: reset it when the provider changes.
const setProvider = value => {
  if (value === form.provider) return;
  form.provider = value;
  form.model = '';
};

const payload = () => ({
  enabled: form.enabled,
  monthly_budget_cents: budgetCents.value,
  alert_threshold_percent: thresholdValue.value,
  provider: form.provider || null,
  model: form.model || null,
});

// Usage card
const percent = computed(() => usage.value.percent_used ?? null);
const level = computed(() => usageLevel(percent.value, savedThreshold.value));
const barWidth = computed(() => `${Math.min(percent.value || 0, 100)}%`);
const hasBudget = computed(
  () => usage.value.budget_cents !== null && usage.value.budget_cents > 0
);
const money = (cents, options) => formatCents(cents, locale.value, options);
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
  if (validationError.value || isSaving.value) return;
  isSaving.value = true;
  saveError.value = '';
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
const errorLabel = code => {
  if (!code) return '';
  return ERROR_LABELS[code]?.() || t('CRM_AI.USAGE.ERROR_CODE.OTHER', { code });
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
  <SettingsLayout>
    <template #header>
      <BaseSettingsHeader
        :title="t('CRM_AI.TITLE')"
        :description="t('CRM_AI.DESCRIPTION')"
      />
    </template>
    <template #body>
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
          <p
            v-if="!providerStatus.configured"
            role="status"
            class="rounded-xl bg-n-amber-3 text-n-amber-11 px-4 py-3 text-body-main mb-0"
            data-testid="ai-provider-missing"
          >
            {{ t('CRM_AI.PROVIDER_MISSING') }}
          </p>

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
              class="flex items-start justify-between gap-4 rounded-xl outline outline-1 -outline-offset-1 outline-n-weak px-4 py-3"
            >
              <div class="flex flex-col gap-1">
                <span class="text-heading-3 text-n-slate-12">
                  {{ t('CRM_AI.FORM.ENABLED') }}
                </span>
                <span class="text-body-main text-n-slate-11">
                  {{ t('CRM_AI.FORM.ENABLED_HELP') }}
                </span>
              </div>
              <Switch
                v-model="form.enabled"
                data-testid="ai-enabled"
                :aria-label="t('CRM_AI.FORM.ENABLED')"
              />
            </section>

            <section
              class="flex flex-col gap-4 rounded-xl outline outline-1 -outline-offset-1 outline-n-weak p-4"
            >
              <h3 class="text-heading-3 text-n-slate-12 mb-0">
                {{ t('CRM_AI.FORM.BUDGET_TITLE') }}
              </h3>
              <div class="grid grid-cols-1 sm:grid-cols-2 gap-3">
                <div class="flex flex-col gap-1">
                  <Input
                    v-model="form.budget"
                    data-testid="ai-budget"
                    inputmode="decimal"
                    :label="t('CRM_AI.FORM.BUDGET')"
                    :placeholder="t('CRM_AI.FORM.BUDGET_PLACEHOLDER')"
                  />
                  <p class="text-label-small text-n-slate-11 mb-0">
                    {{ t('CRM_AI.FORM.BUDGET_HELP') }}
                  </p>
                </div>
                <div class="flex flex-col gap-1">
                  <Input
                    v-model="form.threshold"
                    type="number"
                    min="1"
                    max="100"
                    data-testid="ai-threshold"
                    :label="t('CRM_AI.FORM.THRESHOLD')"
                  />
                  <p class="text-label-small text-n-slate-11 mb-0">
                    {{ t('CRM_AI.FORM.THRESHOLD_HELP') }}
                  </p>
                </div>
              </div>
            </section>

            <section
              class="flex flex-col gap-4 rounded-xl outline outline-1 -outline-offset-1 outline-n-weak p-4"
            >
              <div class="flex flex-col gap-1">
                <h3 class="text-heading-3 text-n-slate-12 mb-0">
                  {{ t('CRM_AI.FORM.PROVIDER_TITLE') }}
                </h3>
                <p class="text-label-small text-n-slate-11 mb-0">
                  {{ t('CRM_AI.FORM.PROVIDER_HELP') }}
                </p>
              </div>
              <div class="grid grid-cols-1 sm:grid-cols-2 gap-3">
                <div class="flex flex-col gap-1">
                  <span class="text-heading-3 text-n-slate-12">
                    {{ t('CRM_AI.FORM.PROVIDER') }}
                  </span>
                  <Select
                    :model-value="form.provider"
                    data-testid="ai-provider"
                    :options="providerOptions"
                    :aria-label="t('CRM_AI.FORM.PROVIDER')"
                    @update:model-value="setProvider"
                  />
                </div>
                <div class="flex flex-col gap-1">
                  <span class="text-heading-3 text-n-slate-12">
                    {{ t('CRM_AI.FORM.MODEL') }}
                  </span>
                  <Select
                    v-model="form.model"
                    data-testid="ai-model"
                    :options="modelOptions"
                    :aria-label="t('CRM_AI.FORM.MODEL')"
                  />
                </div>
              </div>
            </section>

            <p
              v-if="validationError"
              class="text-body-main text-n-ruby-11 mb-0"
              data-testid="ai-validation"
            >
              {{ validationError }}
            </p>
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
                :disabled="isSaving || !!validationError"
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
                      {{ errorLabel(row.error_code) }}
                    </p>
                  </td>
                  <td class="px-3 py-2 text-n-slate-11 whitespace-nowrap">
                    {{ row.model || '—' }}
                  </td>
                  <td class="px-3 py-2 text-n-slate-11 whitespace-nowrap">
                    {{
                      t('CRM_AI.USAGE.TOKENS', {
                        input: row.input_tokens,
                        output: row.output_tokens,
                      })
                    }}
                  </td>
                  <td class="px-3 py-2 text-n-slate-11 whitespace-nowrap">
                    {{ money(row.cost_cents, { maxDigits: 4 }) }}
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
    </template>
  </SettingsLayout>
</template>
