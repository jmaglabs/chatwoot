<script setup>
import { computed, onMounted, reactive, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import CrmSendGuardsAPI from 'dashboard/api/crmSendGuards';
import Input from 'dashboard/components-next/input/Input.vue';
import Select from 'dashboard/components-next/select/Select.vue';
import Switch from 'dashboard/components-next/switch/Switch.vue';
import NextButton from 'dashboard/components-next/button/Button.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import { timeZoneOptions } from '../helpers/businessHour';

const props = defineProps({
  inbox: {
    type: Object,
    default: () => ({}),
  },
});

const { t, locale } = useI18n();
const label = key => t(`CRM_SEND_GUARDS.${key}`);

// Monday first, as people read a week here; values follow Ruby's wday (0 = Sunday).
const DAYS = [
  { value: 1, key: 'MON' },
  { value: 2, key: 'TUE' },
  { value: 3, key: 'WED' },
  { value: 4, key: 'THU' },
  { value: 5, key: 'FRI' },
  { value: 6, key: 'SAT' },
  { value: 0, key: 'SUN' },
];
const ALL_DAYS = [0, 1, 2, 3, 4, 5, 6];
const STATUSES = ['queued', 'sent', 'failed', 'cancelled', 'skipped'];
const SOURCES = [
  'followup',
  'ai_agent',
  'ai_router',
  'ai_closed',
  'ai_handoff',
  'ai_case',
  'campaign',
  'lead_source',
  'test',
  'ai_team',
  'instagram_comment',
];
const ERROR_CODES = [
  'conversation_missing',
  'inbox_changed',
  'inbox_missing',
  'inbox_disconnected',
  'contact_blocked',
  'contact_blacklisted',
  'contact_ai_blocked',
  'messaging_window_closed',
  'message_invalid',
  'contact_opted_out',
  'marketing_opted_out',
  'unwanted_contact',
  'account_paused',
  'human_took_over',
  'conversation_closed',
  'ai_turned_off',
  'module_disabled',
];
// Red only for failures, amber only for what is still waiting.
const STATUS_CLASSES = {
  sent: 'bg-n-teal-3 text-n-teal-11',
  queued: 'bg-n-amber-3 text-n-amber-11',
  failed: 'bg-n-ruby-3 text-n-ruby-11',
  cancelled: 'bg-n-slate-3 text-n-slate-11',
  skipped: 'bg-n-slate-3 text-n-slate-11',
};

const isLoading = ref(true);
const loadFailed = ref(false);
const isSaving = ref(false);
const saveError = ref('');
const effectiveTimezone = ref('');

const form = reactive({
  enabled: false,
  minIntervalSeconds: '',
  randomDelayMinSeconds: '',
  randomDelayMaxSeconds: '',
  windowStart: '',
  windowEnd: '',
  windowDays: [...ALL_DAYS],
  timezone: '',
  hourlyCap: '',
  dailyCap: '',
  maxBubbleChars: '',
});

const blankIfNull = value =>
  value === null || value === undefined ? '' : value;
const toInt = value => (value === '' || value === null ? null : Number(value));
const toZero = value => toInt(value) ?? 0;
const toTime = value => (value ? String(value).slice(0, 5) : null);

const applyGuard = guard => {
  form.enabled = !!guard.enabled;
  form.minIntervalSeconds = blankIfNull(guard.min_interval_seconds);
  form.randomDelayMinSeconds = blankIfNull(guard.random_delay_min_seconds);
  form.randomDelayMaxSeconds = blankIfNull(guard.random_delay_max_seconds);
  form.windowStart = blankIfNull(guard.window_start);
  form.windowEnd = blankIfNull(guard.window_end);
  form.windowDays = Array.isArray(guard.window_days)
    ? [...guard.window_days]
    : [...ALL_DAYS];
  form.timezone = blankIfNull(guard.timezone);
  form.hourlyCap = blankIfNull(guard.hourly_cap);
  form.dailyCap = blankIfNull(guard.daily_cap);
  form.maxBubbleChars = blankIfNull(guard.max_bubble_chars);
  effectiveTimezone.value = guard.effective_timezone || '';
};

const payload = () => ({
  enabled: form.enabled,
  min_interval_seconds: toZero(form.minIntervalSeconds),
  random_delay_min_seconds: toZero(form.randomDelayMinSeconds),
  random_delay_max_seconds: toZero(form.randomDelayMaxSeconds),
  window_start: toTime(form.windowStart),
  window_end: toTime(form.windowEnd),
  window_days: [...form.windowDays].sort((a, b) => a - b),
  timezone: form.timezone || null,
  hourly_cap: toInt(form.hourlyCap),
  daily_cap: toInt(form.dailyCap),
  max_bubble_chars: toInt(form.maxBubbleChars),
});

const validationError = computed(() => {
  if (toZero(form.randomDelayMaxSeconds) < toZero(form.randomDelayMinSeconds)) {
    return label('VALIDATION.DELAY_ORDER');
  }
  if (!!form.windowStart !== !!form.windowEnd) {
    return label('VALIDATION.WINDOW_INCOMPLETE');
  }
  if (form.windowStart && form.windowStart === form.windowEnd) {
    return label('VALIDATION.WINDOW_SAME_TIME');
  }
  if (!form.windowDays.length) return label('VALIDATION.DAYS_BLANK');
  return '';
});

const timezoneOptions = computed(() => {
  const seen = new Set();
  const options = timeZoneOptions().filter(option => {
    if (seen.has(option.value)) return false;
    seen.add(option.value);
    return true;
  });
  // Keep a saved zone selectable even when the list above does not carry it.
  if (form.timezone && !seen.has(form.timezone)) {
    options.unshift({ label: form.timezone, value: form.timezone });
  }
  return options;
});

const isDaySelected = day => form.windowDays.includes(day);
const toggleDay = day => {
  form.windowDays = isDaySelected(day)
    ? form.windowDays.filter(value => value !== day)
    : [...form.windowDays, day];
};

const loadGuard = async () => {
  isLoading.value = true;
  loadFailed.value = false;
  try {
    const { data } = await CrmSendGuardsAPI.get(props.inbox.id);
    applyGuard(data);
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
    const { data } = await CrmSendGuardsAPI.update(props.inbox.id, payload());
    applyGuard(data);
    useAlert(label('SAVED'));
  } catch (error) {
    saveError.value = error?.response?.data?.message || label('SAVE_ERROR');
  } finally {
    isSaving.value = false;
  }
};

// Outbound queue
const rows = ref([]);
const nextPage = ref(null);
const statusFilter = ref('');
const isQueueLoading = ref(false);
const queueFailed = ref(false);

const loadQueue = async ({ append = false } = {}) => {
  isQueueLoading.value = true;
  queueFailed.value = false;
  const params = {};
  if (statusFilter.value) params.status = statusFilter.value;
  if (append && nextPage.value) params.page = nextPage.value;
  try {
    const { data } = await CrmSendGuardsAPI.listOutbound(
      props.inbox.id,
      params
    );
    const payloadRows = data?.payload || [];
    rows.value = append ? [...rows.value, ...payloadRows] : payloadRows;
    nextPage.value = data?.meta?.next_page || null;
  } catch (_) {
    queueFailed.value = true;
  } finally {
    isQueueLoading.value = false;
  }
};

const setFilter = status => {
  statusFilter.value = status;
  loadQueue();
};

const filters = computed(() => [
  { value: '', label: label('QUEUE.FILTER_ALL') },
  ...STATUSES.map(status => ({
    value: status,
    label: label(`QUEUE.STATUS.${status.toUpperCase()}`),
  })),
]);

const statusLabel = status =>
  STATUSES.includes(status)
    ? label(`QUEUE.STATUS.${status.toUpperCase()}`)
    : status;
const statusClass = status => STATUS_CLASSES[status] || STATUS_CLASSES.skipped;
const sourceLabel = source =>
  SOURCES.includes(source)
    ? label(`QUEUE.SOURCE.${source.toUpperCase()}`)
    : label('QUEUE.SOURCE.OTHER');
const errorLabel = code => {
  if (!code) return '';
  return ERROR_CODES.includes(code)
    ? label(`QUEUE.ERROR_CODE.${code.toUpperCase()}`)
    : t('CRM_SEND_GUARDS.QUEUE.ERROR_CODE.OTHER', { code });
};

const dateFormatter = computed(
  () =>
    new Intl.DateTimeFormat(String(locale.value || 'en').replace('_', '-'), {
      dateStyle: 'short',
      timeStyle: 'short',
    })
);
const rowTime = row => {
  const value = row.status === 'sent' ? row.sent_at : row.scheduled_at;
  if (!value) return '';
  const date = new Date(value);
  return Number.isNaN(date.getTime()) ? '' : dateFormatter.value.format(date);
};

onMounted(() => {
  loadGuard();
  loadQueue();
});
</script>

<template>
  <div class="flex flex-col gap-6 pb-10">
    <div class="flex flex-col gap-1">
      <h2 class="text-heading-2 text-n-slate-12">{{ label('TITLE') }}</h2>
      <p class="text-body-main text-n-slate-11 mb-0">
        {{ label('DESCRIPTION') }}
      </p>
    </div>

    <div
      v-if="isLoading"
      class="flex items-center gap-2 text-n-slate-11 text-body-main"
      data-testid="guard-loading"
    >
      <Spinner />
      {{ label('LOADING') }}
    </div>

    <div
      v-else-if="loadFailed"
      role="alert"
      class="flex items-center justify-between gap-3 rounded-xl bg-n-ruby-3 text-n-ruby-11 px-4 py-3 text-body-main"
    >
      <span>{{ label('LOAD_ERROR') }}</span>
      <NextButton
        data-testid="guard-retry"
        :label="label('RETRY')"
        slate
        faded
        sm
        @click="loadGuard"
      />
    </div>

    <form
      v-else
      class="flex flex-col gap-4"
      data-testid="guard-form"
      @submit.prevent="save"
    >
      <section
        class="flex items-start justify-between gap-4 rounded-xl outline outline-1 -outline-offset-1 outline-n-weak px-4 py-3"
      >
        <div class="flex flex-col gap-1">
          <span class="text-heading-3 text-n-slate-12">
            {{ label('ENABLED.LABEL') }}
          </span>
          <span class="text-body-main text-n-slate-11">
            {{ label('ENABLED.HELP') }}
          </span>
        </div>
        <Switch
          v-model="form.enabled"
          data-testid="guard-enabled"
          :aria-label="label('ENABLED.LABEL')"
        />
      </section>

      <section
        class="flex flex-col gap-4 rounded-xl outline outline-1 -outline-offset-1 outline-n-weak p-4"
      >
        <h3 class="text-heading-3 text-n-slate-12 mb-0">
          {{ label('PACING.TITLE') }}
        </h3>
        <div class="flex flex-col gap-1">
          <Input
            v-model="form.minIntervalSeconds"
            type="number"
            data-testid="guard-interval"
            :label="label('PACING.INTERVAL_LABEL')"
            placeholder="0"
          />
          <p class="text-label-small text-n-slate-11 mb-0">
            {{ label('PACING.INTERVAL_HELP') }}
          </p>
        </div>
        <div class="flex flex-col gap-1">
          <div class="grid grid-cols-1 sm:grid-cols-2 gap-3">
            <Input
              v-model="form.randomDelayMinSeconds"
              type="number"
              data-testid="guard-delay-min"
              :label="label('PACING.DELAY_MIN_LABEL')"
              placeholder="0"
            />
            <Input
              v-model="form.randomDelayMaxSeconds"
              type="number"
              data-testid="guard-delay-max"
              :label="label('PACING.DELAY_MAX_LABEL')"
              placeholder="0"
            />
          </div>
          <p class="text-label-small text-n-slate-11 mb-0">
            {{ label('PACING.DELAY_HELP') }}
          </p>
        </div>
      </section>

      <section
        class="flex flex-col gap-4 rounded-xl outline outline-1 -outline-offset-1 outline-n-weak p-4"
      >
        <div class="flex flex-col gap-1">
          <h3 class="text-heading-3 text-n-slate-12 mb-0">
            {{ label('WINDOW.TITLE') }}
          </h3>
          <p class="text-label-small text-n-slate-11 mb-0">
            {{ label('WINDOW.HELP') }}
          </p>
        </div>
        <div class="grid grid-cols-1 sm:grid-cols-2 gap-3">
          <Input
            v-model="form.windowStart"
            type="time"
            data-testid="guard-window-start"
            :label="label('WINDOW.START')"
          />
          <Input
            v-model="form.windowEnd"
            type="time"
            data-testid="guard-window-end"
            :label="label('WINDOW.END')"
          />
        </div>
        <div class="flex flex-col gap-2">
          <span class="text-heading-3 text-n-slate-12">
            {{ label('WINDOW.DAYS') }}
          </span>
          <div class="flex flex-wrap gap-2" role="group">
            <button
              v-for="day in DAYS"
              :key="day.value"
              type="button"
              :data-testid="`guard-day-${day.value}`"
              :aria-pressed="isDaySelected(day.value)"
              class="rounded-lg px-3 py-1.5 text-label-small outline outline-1 -outline-offset-1 transition-colors"
              :class="
                isDaySelected(day.value)
                  ? 'bg-n-brand text-white outline-n-brand'
                  : 'bg-n-alpha-2 text-n-slate-11 outline-n-weak'
              "
              @click="toggleDay(day.value)"
            >
              {{ label(`DAYS.${day.key}`) }}
            </button>
          </div>
        </div>
        <div class="flex flex-col gap-1">
          <span class="text-heading-3 text-n-slate-12">
            {{ label('WINDOW.TIMEZONE') }}
          </span>
          <Select
            v-model="form.timezone"
            data-testid="guard-timezone"
            :options="timezoneOptions"
            :placeholder="label('WINDOW.TIMEZONE_PLACEHOLDER')"
            :aria-label="label('WINDOW.TIMEZONE')"
          />
          <p
            v-if="effectiveTimezone"
            class="text-label-small text-n-slate-11 mb-0"
            data-testid="guard-effective-timezone"
          >
            {{
              t('CRM_SEND_GUARDS.WINDOW.TIMEZONE_HELP', {
                timezone: effectiveTimezone,
              })
            }}
          </p>
        </div>
      </section>

      <section
        class="flex flex-col gap-4 rounded-xl outline outline-1 -outline-offset-1 outline-n-weak p-4"
      >
        <h3 class="text-heading-3 text-n-slate-12 mb-0">
          {{ label('CAPS.TITLE') }}
        </h3>
        <div class="flex flex-col gap-1">
          <div class="grid grid-cols-1 sm:grid-cols-2 gap-3">
            <Input
              v-model="form.hourlyCap"
              type="number"
              data-testid="guard-hourly-cap"
              :label="label('CAPS.HOURLY')"
              :placeholder="label('CAPS.NO_LIMIT')"
            />
            <Input
              v-model="form.dailyCap"
              type="number"
              data-testid="guard-daily-cap"
              :label="label('CAPS.DAILY')"
              :placeholder="label('CAPS.NO_LIMIT')"
            />
          </div>
          <p class="text-label-small text-n-slate-11 mb-0">
            {{ label('CAPS.HELP') }}
          </p>
        </div>
      </section>

      <section
        class="flex flex-col gap-4 rounded-xl outline outline-1 -outline-offset-1 outline-n-weak p-4"
      >
        <h3 class="text-heading-3 text-n-slate-12 mb-0">
          {{ label('BUBBLE.TITLE') }}
        </h3>
        <div class="flex flex-col gap-1">
          <Input
            v-model="form.maxBubbleChars"
            type="number"
            data-testid="guard-bubble"
            :label="label('BUBBLE.LABEL')"
            :placeholder="label('BUBBLE.PLACEHOLDER')"
          />
          <p class="text-label-small text-n-slate-11 mb-0">
            {{ label('BUBBLE.HELP') }}
          </p>
        </div>
      </section>

      <p
        v-if="validationError"
        class="text-body-main text-n-ruby-11 mb-0"
        data-testid="guard-validation"
      >
        {{ validationError }}
      </p>
      <div
        v-if="saveError"
        role="alert"
        class="rounded-xl bg-n-ruby-3 text-n-ruby-11 px-4 py-3 text-body-main"
        data-testid="guard-save-error"
      >
        {{ saveError }}
      </div>
      <div>
        <NextButton
          type="submit"
          data-testid="guard-save"
          :label="label('SAVE')"
          :is-loading="isSaving"
          :disabled="isSaving || !!validationError"
        />
      </div>
    </form>

    <section class="flex flex-col gap-3" data-testid="outbound-queue">
      <div class="flex items-start justify-between gap-3">
        <div class="flex flex-col gap-1">
          <h3 class="text-heading-3 text-n-slate-12 mb-0">
            {{ label('QUEUE.TITLE') }}
          </h3>
          <p class="text-label-small text-n-slate-11 mb-0">
            {{ label('QUEUE.DESCRIPTION') }}
          </p>
        </div>
        <NextButton
          data-testid="queue-refresh"
          :label="label('QUEUE.REFRESH')"
          icon="i-lucide-refresh-cw"
          slate
          faded
          sm
          :disabled="isQueueLoading"
          @click="loadQueue()"
        />
      </div>

      <div
        class="flex flex-wrap gap-2"
        role="group"
        :aria-label="label('QUEUE.FILTER_LABEL')"
      >
        <button
          v-for="filter in filters"
          :key="filter.value || 'all'"
          type="button"
          :data-testid="`queue-filter-${filter.value || 'all'}`"
          :aria-pressed="statusFilter === filter.value"
          class="rounded-lg px-3 py-1 text-label-small outline outline-1 -outline-offset-1 transition-colors"
          :class="
            statusFilter === filter.value
              ? 'bg-n-slate-12 text-n-slate-1 outline-n-slate-12'
              : 'bg-n-alpha-2 text-n-slate-11 outline-n-weak'
          "
          @click="setFilter(filter.value)"
        >
          {{ filter.label }}
        </button>
      </div>

      <p
        v-if="queueFailed"
        role="alert"
        class="text-body-main text-n-ruby-11 mb-0"
        data-testid="queue-error"
      >
        {{ label('QUEUE.ERROR') }}
      </p>
      <p
        v-else-if="!rows.length && !isQueueLoading"
        class="text-body-main text-n-slate-11 mb-0"
        data-testid="queue-empty"
      >
        {{ label('QUEUE.EMPTY') }}
      </p>

      <div
        v-if="rows.length"
        class="overflow-x-auto rounded-xl outline outline-1 -outline-offset-1 outline-n-weak"
      >
        <table class="w-full text-left text-body-main">
          <thead class="text-label-small text-n-slate-11">
            <tr>
              <th class="px-3 py-2 font-medium">
                {{ label('QUEUE.COLUMNS.STATUS') }}
              </th>
              <th class="px-3 py-2 font-medium">
                {{ label('QUEUE.COLUMNS.CONVERSATION') }}
              </th>
              <th class="px-3 py-2 font-medium">
                {{ label('QUEUE.COLUMNS.CONTENT') }}
              </th>
              <th class="px-3 py-2 font-medium">
                {{ label('QUEUE.COLUMNS.SOURCE') }}
              </th>
              <th class="px-3 py-2 font-medium">
                {{ label('QUEUE.COLUMNS.TIME') }}
              </th>
            </tr>
          </thead>
          <tbody>
            <tr
              v-for="row in rows"
              :key="row.id"
              class="border-t border-n-weak align-top"
              data-testid="queue-row"
            >
              <td class="px-3 py-2">
                <span
                  class="inline-flex rounded-md px-2 py-0.5 text-label-small whitespace-nowrap"
                  :class="statusClass(row.status)"
                  :data-status="row.status"
                  data-testid="queue-status"
                >
                  {{ statusLabel(row.status) }}
                </span>
              </td>
              <td class="px-3 py-2 text-n-slate-12 whitespace-nowrap">
                <template v-if="row.conversation_id">
                  {{ `#${row.conversation_id}` }}
                </template>
              </td>
              <td class="px-3 py-2 text-n-slate-12 max-w-xs">
                <p class="truncate mb-0" :title="row.content">
                  {{ row.content }}
                </p>
                <p
                  v-if="row.bubble_index > 0"
                  class="text-label-small text-n-slate-11 mb-0"
                >
                  {{
                    t('CRM_SEND_GUARDS.QUEUE.PART', {
                      number: row.bubble_index + 1,
                    })
                  }}
                </p>
                <p
                  v-if="row.error_code"
                  class="text-label-small mb-0"
                  :class="
                    row.status === 'failed'
                      ? 'text-n-ruby-11'
                      : 'text-n-slate-11'
                  "
                  data-testid="queue-error-code"
                >
                  {{ errorLabel(row.error_code) }}
                </p>
              </td>
              <td class="px-3 py-2 text-n-slate-11 whitespace-nowrap">
                {{ sourceLabel(row.source_type) }}
              </td>
              <td class="px-3 py-2 text-n-slate-11 whitespace-nowrap">
                {{ rowTime(row) }}
              </td>
            </tr>
          </tbody>
        </table>
      </div>

      <div v-if="nextPage">
        <NextButton
          data-testid="queue-load-more"
          :label="label('QUEUE.LOAD_MORE')"
          slate
          faded
          sm
          :is-loading="isQueueLoading"
          :disabled="isQueueLoading"
          @click="loadQueue({ append: true })"
        />
      </div>
    </section>
  </div>
</template>
