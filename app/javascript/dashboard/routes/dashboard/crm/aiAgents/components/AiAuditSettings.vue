<script setup>
import { computed, reactive, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAccount } from 'dashboard/composables/useAccount';
import { useMapGetter } from 'dashboard/composables/store';
import { useAlert } from 'dashboard/composables';
import CrmAiAuditAPI from 'dashboard/api/crmAiAudit';
import Button from 'dashboard/components-next/button/Button.vue';
import Checkbox from 'dashboard/components-next/checkbox/Checkbox.vue';
import Switch from 'dashboard/components-next/switch/Switch.vue';
import { formatUsd } from '../../../settings/crmAi/helpers';
import { ACTIVITY_TABS, ROUTES, RUN_VIEWS, formatDate } from '../helpers';
import { skipText } from '../backgroundRuns';
import {
  AUDIENCES,
  AUDIT_LIMITS,
  FIELD_CLASS,
  settingParams,
  validDailyLimit,
  validRunAt,
} from '../audit';

// How the daily audit runs: on or off, at what time, which inboxes, whose
// service (people, AI or both), calls, the daily limit and whether each
// attendant sees their own summary. Shows what it may cost before it is on.
// The daily limit is "Todas as conversas do dia" (no limit, the default) or at
// most N a day. Inside the Curador e Auditor it is the Curador's (one choice
// for both parts): limitFromCurator hides it and saves dailyLimit (null = all).
const props = defineProps({
  data: { type: Object, required: true },
  limitFromCurator: { type: Boolean, default: false },
  dailyLimit: { type: Number, default: null },
});
const emit = defineEmits(['saved']);

const { t, locale } = useI18n();
const { accountScopedRoute } = useAccount();
const inboxes = useMapGetter('inboxes/getInboxes');

const form = reactive({});
const isSaving = ref(false);

// null: all the conversations of the day; the field keeps a number to start from.
const applyLimit = limit => {
  form.daily_all = limit == null;
  form.daily_limit = limit ?? 100;
};
const reset = () => {
  const setting = props.data.setting || {};
  Object.assign(form, {
    enabled: Boolean(setting.enabled),
    run_at: setting.run_at || '23:00',
    audience: setting.audience || 'both',
    inbox_ids: [...(setting.inbox_ids || [])].map(Number),
    include_calls: setting.include_calls !== false,
    share_with_agents: Boolean(setting.share_with_agents),
  });
  applyLimit(props.limitFromCurator ? props.dailyLimit : setting.daily_limit);
};
watch(() => props.data, reset, { immediate: true });
watch(
  () => props.dailyLimit,
  limit => {
    if (props.limitFromCurator) applyLimit(limit);
  }
);

const activeCriteria = computed(
  () => (props.data.criteria || []).filter(criterion => criterion.active).length
);
const runAtValid = computed(() => validRunAt(form.run_at));
const limitValid = computed(
  () => form.daily_all || validDailyLimit(form.daily_limit)
);
const needsCriteria = computed(() => form.enabled && !activeCriteria.value);
const canSave = computed(
  () =>
    runAtValid.value &&
    limitValid.value &&
    !needsCriteria.value &&
    !isSaving.value
);

const audienceLabel = audience =>
  ({
    both: t('CRM_AI_AUDIT.SETTINGS.AUDIENCE_BOTH'),
    humans: t('CRM_AI_AUDIT.SETTINGS.AUDIENCE_HUMANS'),
    ai: t('CRM_AI_AUDIT.SETTINGS.AUDIENCE_AI'),
  })[audience];

const toggleInbox = (id, checked) => {
  form.inbox_ids = checked
    ? [...new Set([...form.inbox_ids, id])]
    : form.inbox_ids.filter(value => value !== id);
};

const estimate = computed(() => props.data.estimate || {});
const money = cents => formatUsd(cents, locale.value);
const estimateText = computed(() => {
  const n = estimate.value.reviews_per_day || 0;
  // Plural by n: "cerca de 1 atendimento", "cerca de 2 atendimentos".
  return t(
    'CRM_AI_AUDIT.SETTINGS.ESTIMATE',
    {
      n,
      daily: money(estimate.value.daily_cents),
      monthly: money(estimate.value.monthly_cents),
    },
    n
  );
});
const estimateBasis = computed(() =>
  estimate.value.basis === 'history'
    ? t('CRM_AI_AUDIT.SETTINGS.ESTIMATE_HISTORY', {
        each: money(estimate.value.per_review_cents),
      })
    : t('CRM_AI_AUDIT.SETTINGS.ESTIMATE_PRICE', {
        each: money(estimate.value.per_review_cents),
      })
);
const maxText = computed(() =>
  estimate.value.max_daily_cents == null
    ? ''
    : t('CRM_AI_AUDIT.SETTINGS.ESTIMATE_MAX', {
        max: money(estimate.value.max_daily_cents),
      })
);

const lastRun = computed(() => props.data.last_run);
const lastRunText = computed(() => {
  const run = lastRun.value;
  if (!run) return t('CRM_AI_AUDIT.SETTINGS.NEVER_RAN');
  const when = formatDate(run.started_at, locale.value);
  if (run.status === 'skipped') {
    return t('CRM_AI_AUDIT.SETTINGS.LAST_SKIPPED', {
      when,
      reason: skipText(t, run.skip_reason),
    });
  }
  if (run.status === 'error') {
    return t('CRM_AI_AUDIT.SETTINGS.LAST_ERROR', { when });
  }
  if (run.status === 'running') {
    return t('CRM_AI_AUDIT.SETTINGS.LAST_RUNNING', { when });
  }
  return t(
    'CRM_AI_AUDIT.SETTINGS.LAST_OK',
    { when, n: run.items_processed },
    run.items_processed
  );
});
const runsLink = computed(() =>
  accountScopedRoute(
    ROUTES.ACTIVITY,
    {},
    {
      aba: ACTIVITY_TABS.RUNS,
      ver: RUN_VIEWS.BACKGROUND,
      tipo: 'daily_audit',
    }
  )
);

const save = async () => {
  if (!canSave.value) return;
  isSaving.value = true;
  try {
    const { data } = await CrmAiAuditAPI.update(settingParams(form));
    emit('saved', data);
    useAlert(t('CRM_AI_AUDIT.SETTINGS.SAVED'));
  } catch (error) {
    useAlert(t('CRM_AI_AUDIT.SETTINGS.SAVE_ERROR'));
  } finally {
    isSaving.value = false;
  }
};
</script>

<template>
  <section
    class="flex flex-col min-w-0 gap-4 p-4 rounded-xl bg-n-solid-1 outline outline-1 -outline-offset-1 outline-n-container"
    data-testid="audit-settings"
  >
    <div class="flex items-start gap-3">
      <div class="flex flex-col flex-1 min-w-0 gap-1">
        <h2 class="mb-0 text-base font-medium break-words text-n-slate-12">
          {{ t('CRM_AI_AUDIT.SETTINGS.TITLE') }}
        </h2>
        <p class="mb-0 text-xs break-words text-n-slate-11">
          {{ t('CRM_AI_AUDIT.SETTINGS.HELP') }}
        </p>
      </div>
      <label class="flex items-center gap-2 text-sm shrink-0 text-n-slate-12">
        <Switch v-model="form.enabled" data-testid="audit-enabled" />
        {{
          form.enabled
            ? t('CRM_AI_AUDIT.SETTINGS.ON')
            : t('CRM_AI_AUDIT.SETTINGS.OFF')
        }}
      </label>
    </div>
    <p
      v-if="needsCriteria"
      role="alert"
      data-testid="audit-needs-criteria"
      class="mb-0 text-sm text-n-ruby-11"
    >
      {{ t('CRM_AI_AUDIT.SETTINGS.NEEDS_CRITERIA') }}
    </p>

    <div class="grid grid-cols-1 gap-4 sm:grid-cols-2">
      <label class="flex flex-col min-w-0 gap-1 text-sm text-n-slate-12">
        {{ t('CRM_AI_AUDIT.SETTINGS.RUN_AT') }}
        <input
          v-model="form.run_at"
          type="time"
          data-testid="audit-run-at"
          :class="FIELD_CLASS"
          class="max-w-40"
        />
        <span class="text-xs break-words text-n-slate-11">
          {{
            t('CRM_AI_AUDIT.SETTINGS.RUN_AT_HELP', {
              zone: data.timezone || '',
            })
          }}
        </span>
      </label>
      <fieldset
        v-if="!limitFromCurator"
        class="flex flex-col min-w-0 gap-2 p-0 m-0 border-0"
        data-testid="audit-daily-mode"
      >
        <legend class="mb-1 text-sm text-n-slate-12">
          {{ t('CRM_AI_AUDIT.SETTINGS.DAILY_LIMIT') }}
        </legend>
        <label class="flex items-start gap-2 text-sm text-n-slate-12">
          <input
            v-model="form.daily_all"
            type="radio"
            class="mt-1"
            name="audit-daily-mode"
            :value="true"
            data-testid="audit-daily-all"
          />
          <span class="min-w-0 break-words">
            {{ t('CRM_AI_AUDIT.SETTINGS.DAILY_ALL') }}
          </span>
        </label>
        <label
          class="flex flex-wrap items-center gap-2 text-sm text-n-slate-12"
        >
          <input
            v-model="form.daily_all"
            type="radio"
            name="audit-daily-mode"
            :value="false"
            data-testid="audit-daily-max"
          />
          <span class="break-words">
            {{ t('CRM_AI_AUDIT.SETTINGS.DAILY_MAX') }}
          </span>
          <span class="inline-flex items-center gap-2">
            <input
              v-model.number="form.daily_limit"
              type="number"
              min="1"
              :max="AUDIT_LIMITS.DAILY_LIMIT"
              :aria-label="t('CRM_AI_AUDIT.SETTINGS.DAILY_MAX_FIELD')"
              :disabled="form.daily_all"
              data-testid="audit-daily-limit"
              :class="FIELD_CLASS"
              class="!mb-0 !w-20"
            />
            <span class="break-words">
              {{ t('CRM_AI_AUDIT.SETTINGS.DAILY_MAX_SUFFIX') }}
            </span>
          </span>
        </label>
        <span
          v-if="!limitValid"
          role="alert"
          class="text-xs break-words text-n-ruby-11"
        >
          {{
            t('CRM_AI_AUDIT.SETTINGS.DAILY_LIMIT_HELP', {
              max: AUDIT_LIMITS.DAILY_LIMIT,
            })
          }}
        </span>
      </fieldset>
    </div>

    <fieldset class="flex flex-col min-w-0 gap-2 m-0 p-0 border-0">
      <legend class="mb-1 text-sm text-n-slate-12">
        {{ t('CRM_AI_AUDIT.SETTINGS.AUDIENCE') }}
      </legend>
      <div class="flex flex-wrap gap-x-6 gap-y-2">
        <label
          v-for="audience in AUDIENCES"
          :key="audience"
          class="flex items-center gap-2 text-sm cursor-pointer text-n-slate-12"
        >
          <input
            v-model="form.audience"
            type="radio"
            name="audit-audience"
            :value="audience"
            :data-testid="`audit-audience-${audience}`"
          />
          <span class="break-words">{{ audienceLabel(audience) }}</span>
        </label>
      </div>
    </fieldset>

    <fieldset class="flex flex-col min-w-0 gap-2 m-0 p-0 border-0">
      <legend class="mb-1 text-sm text-n-slate-12">
        {{ t('CRM_AI_AUDIT.SETTINGS.INBOXES') }}
      </legend>
      <p class="mb-0 text-xs break-words text-n-slate-11">
        {{ t('CRM_AI_AUDIT.SETTINGS.INBOXES_HELP') }}
      </p>
      <ul
        v-if="inboxes.length"
        class="grid grid-cols-1 gap-2 m-0 list-none sm:grid-cols-2"
      >
        <li v-for="inbox in inboxes" :key="inbox.id" class="min-w-0">
          <label
            class="flex items-center gap-2 text-sm cursor-pointer text-n-slate-12"
          >
            <Checkbox
              class="shrink-0"
              data-testid="audit-inbox"
              :model-value="form.inbox_ids.includes(inbox.id)"
              @update:model-value="checked => toggleInbox(inbox.id, checked)"
            />
            <span class="min-w-0 break-words">{{ inbox.name }}</span>
          </label>
        </li>
      </ul>
    </fieldset>

    <div class="flex flex-col gap-2">
      <label
        class="flex items-start gap-2 text-sm cursor-pointer text-n-slate-12"
      >
        <Checkbox
          v-model="form.include_calls"
          class="mt-0.5 shrink-0"
          data-testid="audit-include-calls"
        />
        <span class="flex flex-col min-w-0 gap-0.5">
          <span class="break-words">{{
            t('CRM_AI_AUDIT.SETTINGS.CALLS')
          }}</span>
          <span class="text-xs break-words text-n-slate-11">{{
            t('CRM_AI_AUDIT.SETTINGS.CALLS_HELP')
          }}</span>
        </span>
      </label>
      <label
        class="flex items-start gap-2 text-sm cursor-pointer text-n-slate-12"
      >
        <Checkbox
          v-model="form.share_with_agents"
          class="mt-0.5 shrink-0"
          data-testid="audit-share"
        />
        <span class="flex flex-col min-w-0 gap-0.5">
          <span class="break-words">{{
            t('CRM_AI_AUDIT.SETTINGS.SHARE')
          }}</span>
          <span class="text-xs break-words text-n-slate-11">{{
            t('CRM_AI_AUDIT.SETTINGS.SHARE_HELP')
          }}</span>
        </span>
      </label>
    </div>

    <div
      class="flex flex-col gap-1 p-3 rounded-lg bg-n-alpha-1"
      data-testid="audit-estimate"
    >
      <span class="text-sm font-medium break-words text-n-slate-12">
        {{ estimateText }}
      </span>
      <span class="text-xs break-words text-n-slate-11">
        {{ estimateBasis }} {{ maxText }}
      </span>
    </div>

    <p
      class="flex flex-wrap items-center mb-0 text-xs gap-x-2 gap-y-1 text-n-slate-11"
      data-testid="audit-last-run"
    >
      <span class="break-words">{{ lastRunText }}</span>
      <RouterLink
        :to="runsLink"
        class="font-medium text-n-blue-11 hover:underline"
      >
        {{ t('CRM_AI_AUDIT.SETTINGS.SEE_RUNS') }}
      </RouterLink>
    </p>

    <div class="flex flex-wrap justify-end gap-2">
      <Button
        data-testid="audit-settings-save"
        :label="t('CRM_AI_AUDIT.SETTINGS.SAVE')"
        size="sm"
        type="button"
        :disabled="!canSave"
        :is-loading="isSaving"
        @click="save"
      />
    </div>
  </section>
</template>
