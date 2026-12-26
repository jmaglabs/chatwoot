<script setup>
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute, useRouter } from 'vue-router';
import { useAccount } from 'dashboard/composables/useAccount';
import { useAlert } from 'dashboard/composables';
import CrmAiAuditAPI from 'dashboard/api/crmAiAudit';
import Button from 'dashboard/components-next/button/Button.vue';
import Checkbox from 'dashboard/components-next/checkbox/Checkbox.vue';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import CrmEmptyState from '../../components/CrmEmptyState.vue';
import { formatUsd } from '../../../settings/crmAi/helpers';
import { skipText } from '../backgroundRuns';
import { ACTIVITY_TABS, ROUTES, RUN_VIEWS, formatDate } from '../helpers';
import AiAuditScore from './AiAuditScore.vue';

// Uso e auditoria da IA > Conversas: the conversations answered from a day on
// (and up to a day, optional) with their audit. The administrator audits the
// ones without an audit (all of the period or the selected ones), or marks an
// audited one to be rated again. Before an audit, a dialog shows how many and
// what it may cost. The audit runs in the background, within the monthly
// limit of the AI, and shows up in Execuções > Em segundo plano. The period,
// the state and the page are in the address (de, ate, situacao, pagina).
const emit = defineEmits(['configure']);

const { t, locale } = useI18n();
const route = useRoute();
const router = useRouter();
const { accountScopedRoute } = useAccount();

const RUN_KIND = 'audit_on_demand';
const STATES = ['none', 'marked', 'audited', 'all'];
const PENDING = ['none', 'marked'];
const DEFAULT_DAYS = 7;
const DAY_FORMAT = /^\d{4}-\d{2}-\d{2}$/;
const SEPARATOR = ' · ';
const FIELD =
  'w-full h-9 py-0 mb-0 text-sm border rounded-lg bg-n-alpha-black2 border-n-weak text-n-slate-12';
const STATE_CLASSES = {
  none: 'bg-n-slate-3 text-n-slate-11',
  marked: 'bg-n-amber-3 text-n-amber-11',
  audited: 'bg-n-teal-3 text-n-teal-11',
};

const isoDay = date => {
  const pad = value => String(value).padStart(2, '0');
  return `${date.getFullYear()}-${pad(date.getMonth() + 1)}-${pad(date.getDate())}`;
};
const defaultSince = () => {
  const date = new Date();
  date.setDate(date.getDate() - DEFAULT_DAYS);
  return isoDay(date);
};
const validDay = value => (DAY_FORMAT.test(value || '') ? value : '');

const since = computed(() => validDay(route.query.de) || defaultSince());
const until = computed(() => validDay(route.query.ate));
const state = computed(() =>
  STATES.includes(route.query.situacao) ? route.query.situacao : 'none'
);
const pageNumber = computed(() => Math.max(1, Number(route.query.pagina) || 1));
const period = computed(() => {
  const value = { since: since.value };
  if (until.value) value.until = until.value;
  return value;
});
const periodError = computed(
  () => Boolean(until.value) && until.value < since.value
);

const rows = ref([]);
const meta = ref(null);
const isLoading = ref(true);
const loadError = ref('');
const selected = ref([]);
const opened = ref([]);
const busy = ref(false);
const queued = ref(null);

const setFilter = changes => {
  const query = { ...route.query, ...changes };
  if (!('pagina' in changes)) delete query.pagina;
  Object.keys(query).forEach(key => {
    if (query[key] === undefined || query[key] === null || query[key] === '') {
      delete query[key];
    }
  });
  router.replace({ query });
};

const load = async () => {
  if (periodError.value) {
    rows.value = [];
    meta.value = null;
    isLoading.value = false;
    loadError.value = 'invalid_period';
    return;
  }
  isLoading.value = true;
  loadError.value = '';
  try {
    const { data } = await CrmAiAuditAPI.conversations({
      ...period.value,
      state: state.value,
      page: pageNumber.value,
    });
    rows.value = data.payload || [];
    meta.value = data.meta || null;
    const ids = rows.value.map(row => row.id);
    selected.value = selected.value.filter(id => ids.includes(id));
  } catch (error) {
    rows.value = [];
    loadError.value = error?.response?.data?.error || 'load';
  } finally {
    isLoading.value = false;
  }
};
defineExpose({ load });

watch(
  () => [since.value, until.value, state.value, pageNumber.value],
  () => {
    selected.value = [];
    load();
  },
  { immediate: true }
);

const counts = computed(() => meta.value?.counts || {});
const pending = computed(
  () => (counts.value.none || 0) + (counts.value.marked || 0)
);
const pages = computed(() => meta.value?.pages || 1);
const page = computed(() => meta.value?.page || 1);

// Literal keys, so the i18n checks see every text.
const STATE_LABELS = {
  none: () => t('CRM_AI_AUDIT.CONVERSATIONS.STATE.NONE'),
  marked: () => t('CRM_AI_AUDIT.CONVERSATIONS.STATE.MARKED'),
  audited: () => t('CRM_AI_AUDIT.CONVERSATIONS.STATE.AUDITED'),
  all: () => t('CRM_AI_AUDIT.CONVERSATIONS.STATE.ALL'),
};
const stateOptions = computed(() =>
  STATES.map(value => ({
    value,
    label: t('CRM_AI_AUDIT.CONVERSATIONS.STATE.WITH_COUNT', {
      state: STATE_LABELS[value](),
      n: counts.value[value] ?? 0,
    }),
  }))
);

const BADGES = {
  none: () => t('CRM_AI_AUDIT.CONVERSATIONS.BADGE.NONE'),
  marked: () => t('CRM_AI_AUDIT.CONVERSATIONS.BADGE.MARKED'),
  audited: () => t('CRM_AI_AUDIT.CONVERSATIONS.BADGE.AUDITED'),
};
// A day of the account (YYYY-MM-DD) in the short date of the language.
const dayText = day =>
  new Intl.DateTimeFormat(locale.value.replace('_', '-'), {
    dateStyle: 'short',
  }).format(new Date(`${day}T12:00:00`));

const AUDIT_STATUS = {
  no_transcript: () => t('CRM_AI_AUDIT.CONVERSATIONS.RESULT.NO_TRANSCRIPT'),
  error: () => t('CRM_AI_AUDIT.CONVERSATIONS.RESULT.ERROR'),
  no_customer: () => t('CRM_AI_AUDIT.CONVERSATIONS.RESULT.NO_CUSTOMER'),
  not_applicable: () => t('CRM_AI_AUDIT.CONVERSATIONS.RESULT.NOT_APPLICABLE'),
};
// Why there is no summary, when that is not a failure.
const NO_SUMMARY = {
  no_customer: () => t('CRM_AI_AUDIT.CONVERSATIONS.RESULT.NO_CUSTOMER_HINT'),
  not_applicable: () =>
    t('CRM_AI_AUDIT.CONVERSATIONS.RESULT.NOT_APPLICABLE_HINT'),
};
const noSummaryText = audit =>
  NO_SUMMARY[audit.status]?.() || t('CRM_AI_AUDIT.CONVERSATIONS.RESULT.EMPTY');

const items = computed(() =>
  rows.value.map(row => ({
    row,
    title: [
      t('CRM_AI_AUDIT.CONVERSATIONS.CONVERSATION', { id: row.display_id }),
      row.contact_name,
    ]
      .filter(Boolean)
      .join(SEPARATOR),
    details: [
      row.inbox_name,
      row.assignee_name || t('CRM_AI_AUDIT.CONVERSATIONS.NO_ASSIGNEE'),
      t('CRM_AI_AUDIT.CONVERSATIONS.LAST_REPLY', {
        when: formatDate(row.last_reply_at, locale.value),
      }),
    ]
      .filter(Boolean)
      .join(SEPARATOR),
    stateLabel: (BADGES[row.state] || BADGES.none)(),
    stateClass: STATE_CLASSES[row.state] || STATE_CLASSES.none,
    statusNote: row.audit ? AUDIT_STATUS[row.audit.status]?.() || '' : '',
    score: row.audit?.status === 'rated' ? row.audit.score : null,
    link: accountScopedRoute('inbox_conversation', {
      conversation_id: row.display_id,
    }),
    dayLink: row.audit
      ? {
          query: {
            aba: ACTIVITY_TABS.SUMMARY,
            dia: row.audit.date,
          },
        }
      : null,
  }))
);

const selectedRows = computed(() =>
  rows.value.filter(row => selected.value.includes(row.id))
);
const toAudit = computed(() =>
  selectedRows.value.filter(row => PENDING.includes(row.state))
);
const toMark = computed(() =>
  selectedRows.value.filter(row => row.state === 'audited')
);
const toUnmark = computed(() =>
  selectedRows.value.filter(row => row.state === 'marked')
);
const allSelected = computed(
  () => rows.value.length > 0 && selected.value.length === rows.value.length
);
const someSelected = computed(
  () => selected.value.length > 0 && !allSelected.value
);
const toggleAll = checked => {
  selected.value = checked ? rows.value.map(row => row.id) : [];
};
const toggle = (id, checked) => {
  selected.value = checked
    ? [...new Set([...selected.value, id])]
    : selected.value.filter(value => value !== id);
};
const toggleResult = id => {
  opened.value = opened.value.includes(id)
    ? opened.value.filter(value => value !== id)
    : [...opened.value, id];
};

// Marks (or unmarks) to rate again; it is rated by the next audit by hand.
const mark = async (ids, marked) => {
  if (!ids.length || busy.value) return;
  busy.value = true;
  try {
    await CrmAiAuditAPI.markConversations({ ...period.value, ids, marked });
    useAlert(
      marked
        ? t('CRM_AI_AUDIT.CONVERSATIONS.MARKED', { n: ids.length }, ids.length)
        : t(
            'CRM_AI_AUDIT.CONVERSATIONS.UNMARKED',
            { n: ids.length },
            ids.length
          )
    );
    selected.value = [];
    await load();
  } catch (error) {
    useAlert(t('CRM_AI_AUDIT.CONVERSATIONS.MARK_ERROR'));
  } finally {
    busy.value = false;
  }
};

// The audit by hand: first what it rates and may cost, then the confirmation.
const confirmDialog = ref(null);
const request = ref(null);
const estimate = ref(null);
const isQueueing = ref(false);

const auditBody = () =>
  request.value?.all
    ? { ...period.value, all: true }
    : { ...period.value, ids: request.value?.ids || [] };

const openAudit = async target => {
  if (busy.value) return;
  busy.value = true;
  request.value = target;
  try {
    const params = target.all
      ? { ...period.value, all: 1 }
      : { ...period.value, ids: target.ids };
    const { data } = await CrmAiAuditAPI.conversationsEstimate(params);
    estimate.value = data;
    confirmDialog.value?.open();
  } catch (error) {
    useAlert(t('CRM_AI_AUDIT.CONVERSATIONS.ESTIMATE_ERROR'));
  } finally {
    busy.value = false;
  }
};
const auditAll = () => openAudit({ all: true });
const auditSelected = () =>
  openAudit({ ids: toAudit.value.map(row => row.id) });

const blocker = computed(() => {
  const data = estimate.value;
  if (!data) return '';
  if (data.running) return t('CRM_AI_AUDIT.CONVERSATIONS.CONFIRM.RUNNING');
  if (!data.count) return t('CRM_AI_AUDIT.CONVERSATIONS.CONFIRM.NOTHING');
  if (!data.criteria)
    return t('CRM_AI_AUDIT.CONVERSATIONS.CONFIRM.NO_CRITERIA');
  if (data.blocked_reason) return skipText(t, data.blocked_reason);
  return '';
});
const confirmTitle = computed(() => {
  const n = estimate.value?.count || 0;
  return t('CRM_AI_AUDIT.CONVERSATIONS.CONFIRM.TITLE', { n }, n);
});
const costText = computed(() => {
  const data = estimate.value;
  if (!data) return '';
  return t('CRM_AI_AUDIT.CONVERSATIONS.CONFIRM.COST', {
    total: formatUsd(data.total_cents, locale.value),
    each: formatUsd(data.per_review_cents, locale.value),
  });
});
const leftOver = computed(() => {
  const data = estimate.value;
  if (!data || !request.value?.all) return 0;
  return Math.max(0, (data.pending || 0) - (data.count || 0));
});
const budgetShort = computed(() => {
  const data = estimate.value;
  return (
    data &&
    data.remaining_cents !== null &&
    data.remaining_cents !== undefined &&
    data.total_cents > data.remaining_cents
  );
});
const remainingText = computed(() =>
  formatUsd(estimate.value?.remaining_cents, locale.value)
);
const runsLink = computed(() =>
  accountScopedRoute(
    ROUTES.ACTIVITY,
    {},
    { aba: ACTIVITY_TABS.RUNS, ver: RUN_VIEWS.BACKGROUND, tipo: RUN_KIND }
  )
);

const ERRORS = {
  running: () => t('CRM_AI_AUDIT.CONVERSATIONS.CONFIRM.RUNNING'),
  nothing_to_audit: () => t('CRM_AI_AUDIT.CONVERSATIONS.CONFIRM.NOTHING'),
  no_criteria: () => t('CRM_AI_AUDIT.CONVERSATIONS.CONFIRM.NO_CRITERIA'),
};
const queue = async () => {
  if (blocker.value || isQueueing.value) return;
  isQueueing.value = true;
  try {
    const { data } = await CrmAiAuditAPI.auditConversations(auditBody());
    queued.value = data.queued;
    useAlert(
      t('CRM_AI_AUDIT.CONVERSATIONS.QUEUED', { n: data.queued }, data.queued)
    );
    confirmDialog.value?.close();
    selected.value = [];
  } catch (error) {
    const code = error?.response?.data?.error;
    useAlert(
      ERRORS[code]?.() ||
        (code ? skipText(t, code) : t('CRM_AI_AUDIT.CONVERSATIONS.AUDIT_ERROR'))
    );
  } finally {
    isQueueing.value = false;
  }
};
const configure = () => {
  confirmDialog.value?.close();
  emit('configure');
};
</script>

<template>
  <div class="flex flex-col min-w-0 gap-4">
    <div class="flex flex-wrap items-end gap-3">
      <label
        class="flex flex-col w-full min-w-0 gap-1 mb-0 text-xs sm:w-44 text-n-slate-11"
      >
        {{ t('CRM_AI_AUDIT.CONVERSATIONS.SINCE') }}
        <input
          data-testid="audit-conversations-since"
          type="date"
          :value="since"
          :class="FIELD"
          class="px-2"
          @change="setFilter({ de: $event.target.value })"
        />
      </label>
      <label
        class="flex flex-col w-full min-w-0 gap-1 mb-0 text-xs sm:w-44 text-n-slate-11"
      >
        {{ t('CRM_AI_AUDIT.CONVERSATIONS.UNTIL') }}
        <input
          data-testid="audit-conversations-until"
          type="date"
          :value="until"
          :min="since"
          :class="FIELD"
          class="px-2"
          @change="setFilter({ ate: $event.target.value })"
        />
      </label>
      <label
        class="flex flex-col w-full min-w-0 gap-1 mb-0 text-xs sm:w-64 text-n-slate-11"
      >
        {{ t('CRM_AI_AUDIT.CONVERSATIONS.STATE.LABEL') }}
        <select
          data-testid="audit-conversations-state"
          :value="state"
          :class="FIELD"
          class="ltr:pr-6 rtl:pl-6"
          @change="setFilter({ situacao: $event.target.value })"
        >
          <option
            v-for="option in stateOptions"
            :key="option.value"
            :value="option.value"
          >
            {{ option.label }}
          </option>
        </select>
      </label>
      <Button
        data-testid="audit-conversations-refresh"
        :label="t('CRM_AI_AUDIT.REFRESH')"
        icon="i-lucide-refresh-cw"
        variant="faded"
        color="slate"
        size="sm"
        type="button"
        class="sm:ms-auto"
        :disabled="isLoading"
        @click="load"
      />
    </div>

    <div class="flex flex-wrap items-center gap-2">
      <Button
        data-testid="audit-conversations-all"
        icon="i-lucide-play"
        size="sm"
        type="button"
        class="max-w-full !h-auto min-h-8 py-1.5"
        :disabled="!pending || busy || isLoading"
        @click="auditAll"
      >
        <span class="min-w-0 break-words text-start">
          {{ t('CRM_AI_AUDIT.CONVERSATIONS.AUDIT_ALL', { n: pending }) }}
        </span>
      </Button>
      <p class="m-0 text-xs break-words text-n-slate-11">
        {{ t('CRM_AI_AUDIT.CONVERSATIONS.AUDIT_ALL_HINT') }}
      </p>
    </div>

    <p
      v-if="queued"
      data-testid="audit-conversations-queued"
      role="status"
      class="flex flex-wrap items-center m-0 text-sm gap-x-2 gap-y-1 text-n-teal-11"
    >
      <span class="break-words">
        {{ t('CRM_AI_AUDIT.CONVERSATIONS.QUEUED', { n: queued }, queued) }}
      </span>
      <RouterLink
        :to="runsLink"
        class="font-medium break-words text-n-blue-11 hover:underline"
      >
        {{ t('CRM_AI_AUDIT.CONVERSATIONS.SEE_RUNS') }}
      </RouterLink>
    </p>

    <div v-if="isLoading" class="flex justify-center py-10">
      <Spinner />
    </div>
    <div
      v-else-if="loadError"
      class="flex flex-col items-center gap-3 py-10 text-center"
    >
      <p
        role="alert"
        data-testid="audit-conversations-error"
        class="mb-0 text-sm break-words text-n-ruby-11"
      >
        {{
          loadError === 'invalid_period'
            ? t('CRM_AI_AUDIT.CONVERSATIONS.INVALID_PERIOD')
            : t('CRM_AI_AUDIT.CONVERSATIONS.LOAD_ERROR')
        }}
      </p>
      <Button
        v-if="loadError !== 'invalid_period'"
        :label="t('CRM_AI_AUDIT.RETRY')"
        variant="faded"
        size="sm"
        type="button"
        @click="load"
      />
    </div>
    <CrmEmptyState
      v-else-if="!items.length"
      data-testid="audit-conversations-empty"
      icon="i-lucide-clipboard-check"
      :title="t('CRM_AI_AUDIT.CONVERSATIONS.EMPTY')"
      :hint="t('CRM_AI_AUDIT.CONVERSATIONS.EMPTY_HINT')"
    />
    <template v-else>
      <div
        class="flex flex-wrap items-center gap-x-3 gap-y-2"
        data-testid="audit-conversations-bulk"
      >
        <label
          class="inline-flex items-center gap-2 mb-0 text-sm text-n-slate-12"
        >
          <Checkbox
            data-testid="audit-conversations-select-all"
            :model-value="allSelected"
            :indeterminate="someSelected"
            @update:model-value="toggleAll"
          />
          <span class="break-words">
            {{ t('CRM_AI_AUDIT.CONVERSATIONS.SELECT_PAGE') }}
          </span>
        </label>
        <Button
          v-if="toAudit.length"
          data-testid="audit-conversations-selected"
          size="sm"
          type="button"
          :disabled="busy"
          class="max-w-full !h-auto min-h-8 py-1.5"
          @click="auditSelected"
        >
          <span class="min-w-0 break-words text-start">
            {{
              t('CRM_AI_AUDIT.CONVERSATIONS.AUDIT_SELECTED', {
                n: toAudit.length,
              })
            }}
          </span>
        </Button>
        <Button
          v-if="toMark.length"
          data-testid="audit-conversations-mark"
          variant="faded"
          size="sm"
          type="button"
          :disabled="busy"
          class="max-w-full !h-auto min-h-8 py-1.5"
          @click="
            mark(
              toMark.map(row => row.id),
              true
            )
          "
        >
          <span class="min-w-0 break-words text-start">
            {{
              t('CRM_AI_AUDIT.CONVERSATIONS.MARK_SELECTED', {
                n: toMark.length,
              })
            }}
          </span>
        </Button>
        <Button
          v-if="toUnmark.length"
          data-testid="audit-conversations-unmark"
          variant="faded"
          color="slate"
          size="sm"
          type="button"
          :disabled="busy"
          class="max-w-full !h-auto min-h-8 py-1.5"
          @click="
            mark(
              toUnmark.map(row => row.id),
              false
            )
          "
        >
          <span class="min-w-0 break-words text-start">
            {{
              t('CRM_AI_AUDIT.CONVERSATIONS.UNMARK_SELECTED', {
                n: toUnmark.length,
              })
            }}
          </span>
        </Button>
      </div>

      <ul
        class="flex flex-col m-0 list-none border divide-y rounded-xl border-n-weak divide-n-weak"
      >
        <li
          v-for="item in items"
          :key="item.row.id"
          data-testid="audit-conversation"
          class="flex min-w-0 gap-3 px-4 py-4"
        >
          <div class="pt-0.5 shrink-0">
            <Checkbox
              data-testid="audit-conversation-check"
              :label="item.title"
              :model-value="selected.includes(item.row.id)"
              @update:model-value="checked => toggle(item.row.id, checked)"
            />
          </div>
          <div class="flex flex-col flex-1 min-w-0 gap-1.5">
            <div class="flex flex-wrap items-center gap-2">
              <span
                data-testid="audit-conversation-state"
                class="max-w-full px-2 py-0.5 text-xs font-medium break-words rounded-md"
                :class="item.stateClass"
              >
                {{ item.stateLabel }}
              </span>
              <AiAuditScore v-if="item.score !== null" :score="item.score" />
              <span
                v-if="item.statusNote"
                class="min-w-0 text-xs break-words text-n-slate-11"
              >
                {{ item.statusNote }}
              </span>
            </div>
            <h3
              data-testid="audit-conversation-title"
              class="mb-0 text-sm font-medium break-words text-n-slate-12"
            >
              {{ item.title }}
            </h3>
            <p class="mb-0 text-xs break-words text-n-slate-11">
              {{ item.details }}
            </p>
            <div
              v-if="item.row.audit && opened.includes(item.row.id)"
              data-testid="audit-conversation-result"
              class="flex flex-col gap-1 p-3 mt-1 text-sm rounded-lg bg-n-alpha-1"
            >
              <p
                v-if="item.row.audit.summary"
                class="mb-0 break-words text-n-slate-12"
              >
                {{ item.row.audit.summary }}
              </p>
              <p
                v-if="item.row.audit.improvement"
                class="mb-0 break-words text-n-slate-11"
              >
                {{
                  t('CRM_AI_AUDIT.CONVERSATIONS.RESULT.IMPROVE', {
                    text: item.row.audit.improvement,
                  })
                }}
              </p>
              <p
                v-if="!item.row.audit.summary && !item.row.audit.improvement"
                class="mb-0 break-words text-n-slate-11"
              >
                {{ noSummaryText(item.row.audit) }}
              </p>
              <RouterLink
                :to="item.dayLink"
                class="text-sm font-medium break-words text-n-blue-11 hover:underline"
              >
                {{
                  t('CRM_AI_AUDIT.CONVERSATIONS.RESULT.DAY', {
                    day: dayText(item.row.audit.date),
                  })
                }}
              </RouterLink>
            </div>
            <div class="flex flex-wrap items-center gap-x-4 gap-y-1">
              <RouterLink
                data-testid="audit-conversation-open"
                :to="item.link"
                class="text-sm font-medium break-words text-n-blue-11 hover:underline"
              >
                {{
                  t('CRM_AI_AUDIT.OPEN_CONVERSATION', {
                    id: item.row.display_id,
                  })
                }}
              </RouterLink>
              <button
                v-if="item.row.audit"
                type="button"
                data-testid="audit-conversation-toggle"
                class="p-0 text-sm font-medium text-start break-words bg-transparent border-0 text-n-blue-11 hover:underline"
                :aria-expanded="opened.includes(item.row.id)"
                @click="toggleResult(item.row.id)"
              >
                {{
                  opened.includes(item.row.id)
                    ? t('CRM_AI_AUDIT.CONVERSATIONS.RESULT.HIDE')
                    : t('CRM_AI_AUDIT.CONVERSATIONS.RESULT.SHOW')
                }}
              </button>
              <button
                v-if="item.row.state === 'audited'"
                type="button"
                data-testid="audit-conversation-mark"
                class="p-0 text-sm font-medium text-start break-words bg-transparent border-0 text-n-blue-11 hover:underline disabled:opacity-50"
                :disabled="busy"
                @click="mark([item.row.id], true)"
              >
                {{ t('CRM_AI_AUDIT.CONVERSATIONS.MARK') }}
              </button>
              <button
                v-else-if="item.row.state === 'marked'"
                type="button"
                data-testid="audit-conversation-unmark"
                class="p-0 text-sm font-medium text-start break-words bg-transparent border-0 text-n-slate-11 hover:underline disabled:opacity-50"
                :disabled="busy"
                @click="mark([item.row.id], false)"
              >
                {{ t('CRM_AI_AUDIT.CONVERSATIONS.UNMARK') }}
              </button>
            </div>
          </div>
        </li>
      </ul>

      <div
        v-if="pages > 1"
        data-testid="audit-conversations-pages"
        class="flex flex-wrap items-center justify-between gap-2"
      >
        <Button
          data-testid="audit-conversations-previous"
          :label="t('CRM_AI_AUDIT.CONVERSATIONS.PREVIOUS')"
          icon="i-lucide-chevron-left"
          variant="faded"
          color="slate"
          size="sm"
          type="button"
          :disabled="page <= 1"
          @click="setFilter({ pagina: page - 1 })"
        />
        <span class="text-xs break-words text-n-slate-11">
          {{ t('CRM_AI_AUDIT.CONVERSATIONS.PAGE', { page, pages }) }}
        </span>
        <Button
          data-testid="audit-conversations-next"
          :label="t('CRM_AI_AUDIT.CONVERSATIONS.NEXT')"
          trailing-icon
          icon="i-lucide-chevron-right"
          variant="faded"
          color="slate"
          size="sm"
          type="button"
          :disabled="page >= pages"
          @click="setFilter({ pagina: page + 1 })"
        />
      </div>
    </template>

    <Dialog
      ref="confirmDialog"
      :title="confirmTitle"
      :confirm-button-label="t('CRM_AI_AUDIT.CONVERSATIONS.CONFIRM.OK')"
      :disable-confirm-button="Boolean(blocker)"
      :is-loading="isQueueing"
      @confirm="queue"
    >
      <div
        v-if="estimate"
        data-testid="audit-conversations-confirm"
        class="flex flex-col gap-2 text-sm"
      >
        <p v-if="!blocker" class="mb-0 break-words text-n-slate-12">
          {{ costText }}
        </p>
        <p
          v-if="!blocker && estimate.no_customer"
          data-testid="audit-conversations-no-customer"
          class="mb-0 break-words text-n-slate-11"
        >
          {{
            t(
              'CRM_AI_AUDIT.CONVERSATIONS.CONFIRM.NO_CUSTOMER',
              { n: estimate.no_customer },
              estimate.no_customer
            )
          }}
        </p>
        <p v-if="!blocker" class="mb-0 break-words text-n-slate-11">
          {{ t('CRM_AI_AUDIT.CONVERSATIONS.CONFIRM.BACKGROUND') }}
        </p>
        <p
          v-if="!blocker && leftOver"
          data-testid="audit-conversations-left-over"
          class="mb-0 break-words text-n-slate-11"
        >
          {{
            t(
              'CRM_AI_AUDIT.CONVERSATIONS.CONFIRM.LEFT_OVER',
              { max: estimate.limit, n: leftOver },
              leftOver
            )
          }}
        </p>
        <p
          v-if="!blocker && budgetShort"
          data-testid="audit-conversations-budget"
          class="mb-0 break-words text-n-amber-11"
        >
          {{
            t('CRM_AI_AUDIT.CONVERSATIONS.CONFIRM.BUDGET', {
              left: remainingText,
            })
          }}
        </p>
        <p
          v-if="blocker"
          role="alert"
          data-testid="audit-conversations-blocker"
          class="mb-0 break-words text-n-ruby-11"
        >
          {{ blocker }}
        </p>
        <button
          v-if="blocker && estimate.count && !estimate.criteria"
          type="button"
          class="p-0 text-sm font-medium bg-transparent border-0 text-start text-n-blue-11 hover:underline"
          @click="configure"
        >
          {{ t('CRM_AI_ACTIVITY.CONFIGURE') }}
        </button>
      </div>
    </Dialog>
  </div>
</template>
