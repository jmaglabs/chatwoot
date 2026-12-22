<script setup>
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAccount } from 'dashboard/composables/useAccount';
import { useLeadMark } from 'dashboard/composables/useLeadMark';
import CrmActivityAPI from 'dashboard/api/crmActivity';
import Button from 'dashboard/components-next/button/Button.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import TabBar from 'dashboard/components-next/tabbar/TabBar.vue';
import CrmPageLayout from '../components/CrmPageLayout.vue';
import CrmEmptyState from '../components/CrmEmptyState.vue';
import { ROUTES as FUNNEL_ROUTES } from '../funnels/helpers/constants';

// Feed de Atividades (administrators): cards, AI handoffs, leads and
// follow-ups in one list, newest first. Read only: every row links to the
// place where something can be done.
const { t, te, locale } = useI18n();
const { accountScopedRoute } = useAccount();
const { originText, valueText, lostReasonText, autoReasonText } = useLeadMark();

const TABS = ['', 'tasks', 'ai', 'leads', 'followups'];
const SEPARATOR = ' · ';

const ICONS = {
  task_created: 'i-lucide-square-plus',
  task_moved: 'i-lucide-arrow-right-left',
  task_won: 'i-lucide-trophy',
  task_lost: 'i-lucide-circle-x',
  ai_handoff: 'i-lucide-hand',
  ai_released: 'i-lucide-bot',
  lead_marked: 'i-lucide-user-star',
  lead_unmarked: 'i-lucide-user-minus',
  lead_status_changed: 'i-lucide-list-checks',
  lead_temperature_changed: 'i-lucide-thermometer',
  followup_started: 'i-lucide-play',
  followup_ended: 'i-lucide-flag',
};

const activeIndex = ref(0);
const events = ref([]);
const page = ref(1);
const hasMore = ref(false);
const reachedLimit = ref(false);
const isLoading = ref(true);
const isLoadingMore = ref(false);
const hasError = ref(false);

const tabs = computed(() =>
  TABS.map(key => ({
    key: key || 'all',
    // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
    label: t(`CRM_ACTIVITY.TABS.${(key || 'all').toUpperCase()}`),
  }))
);

const dateFormat = computed(
  () =>
    new Intl.DateTimeFormat(locale.value.replace('_', '-'), {
      dateStyle: 'short',
      timeStyle: 'short',
    })
);

const formatDate = value =>
  value ? dateFormat.value.format(new Date(value)) : '';

// A reason code shown with the label of its screen, or as is when unknown.
const labelOr = (key, fallback) =>
  // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
  te(key) ? t(key) : fallback;

const conversationLabel = id => id ?? '—';
const contactName = event =>
  event.data.contact_name || t('CRM_ACTIVITY.NO_NAME');

const title = event => {
  const { data } = event;
  // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
  return t(`CRM_ACTIVITY.KINDS.${event.kind.toUpperCase()}`, {
    title: data.task_title,
    id: conversationLabel(data.conversation_id),
    name: contactName(event),
    flow: data.flow_name,
  });
};

const leadChange = (field, data) => [
  t('CRM_ACTIVITY.STAGE_MOVE', {
    from: valueText(field, data.from),
    to: valueText(field, data.to),
  }),
  data.reason?.startsWith('auto_')
    ? autoReasonText(data.reason)
    : data.reason && lostReasonText(data.reason, data.reason_text),
  data.task_title
    ? t('CRM_ACTIVITY.LEAD_FROM_CARD', { title: data.task_title })
    : null,
];

// Second line: where it happened and why.
const details = event => {
  const { data } = event;
  switch (event.group) {
    case 'tasks':
      return [
        data.funnel_name,
        data.from_stage
          ? t('CRM_ACTIVITY.STAGE_MOVE', {
              from: data.from_stage,
              to: data.to_stage,
            })
          : data.to_stage,
      ];
    case 'ai':
      return [
        event.kind === 'ai_handoff'
          ? labelOr(
              `CRM_AI_AGENTS.REASONS.${String(data.reason).toUpperCase()}`,
              data.reason
            )
          : null,
        data.agent_name,
        data.contact_name,
      ];
    case 'leads':
      if (event.kind === 'lead_status_changed') {
        return leadChange('status', data);
      }
      if (event.kind === 'lead_temperature_changed') {
        return leadChange('temperature', data);
      }
      // The second line already says who did it.
      return [
        originText(data.origin, data.origin !== 'manual' && data.origin_name),
      ];
    case 'followups':
      return [
        event.kind === 'followup_started'
          ? labelOr(`CRM_FOLLOWUPS.START_REASONS.${data.reason}`, data.reason)
          : labelOr(`CRM_FOLLOWUPS.END_REASONS.${data.reason}`, data.reason),
        data.contact_name,
      ];
    default:
      return [];
  }
};

const detailLine = event => details(event).filter(Boolean).join(SEPARATOR);

const isFailure = event =>
  event.kind === 'followup_ended' && event.data.status === 'failed';

const linkOf = event => {
  const { data } = event;
  if (event.group === 'tasks' && data.task_id) {
    return accountScopedRoute(FUNNEL_ROUTES.TASK, {
      funnelId: data.funnel_id,
      taskId: data.task_id,
    });
  }
  if (event.group === 'leads' && data.contact_id) {
    return accountScopedRoute('contacts_edit', { contactId: data.contact_id });
  }
  if (data.conversation_id) {
    return accountScopedRoute('inbox_conversation', {
      conversation_id: data.conversation_id,
    });
  }
  return null;
};

const metaLine = event =>
  [
    event.actor_name ? t('CRM_ACTIVITY.BY', { name: event.actor_name }) : null,
    formatDate(event.at),
  ]
    .filter(Boolean)
    .join(SEPARATOR);

// Only the latest request may change the list.
let lastRequest = 0;

const load = async ({ more = false } = {}) => {
  lastRequest += 1;
  const request = lastRequest;
  const nextPage = more ? page.value + 1 : 1;
  if (more) {
    isLoadingMore.value = true;
  } else {
    isLoading.value = true;
    events.value = [];
  }
  hasError.value = false;
  try {
    const { data } = await CrmActivityAPI.list({
      group: TABS[activeIndex.value],
      page: nextPage,
    });
    if (request !== lastRequest) return;
    const payload = data.payload || [];
    // New activity shifts the pages: skip rows already on screen.
    const seen = new Set(events.value.map(event => event.id));
    events.value = more
      ? [...events.value, ...payload.filter(event => !seen.has(event.id))]
      : payload;
    page.value = nextPage;
    hasMore.value = Boolean(data.meta?.has_more);
    reachedLimit.value =
      !hasMore.value && nextPage >= (data.meta?.max_page || Infinity);
  } catch (error) {
    if (request === lastRequest) hasError.value = true;
  } finally {
    if (request === lastRequest) {
      isLoading.value = false;
      isLoadingMore.value = false;
    }
  }
};

const selectTab = tab => {
  activeIndex.value = tabs.value.findIndex(item => item.key === tab.key);
};

const limitCount = computed(() => events.value.length);

watch(activeIndex, () => load(), { immediate: true });
</script>

<template>
  <CrmPageLayout
    :title="t('CRM_ACTIVITY.TITLE')"
    :description="t('CRM_ACTIVITY.DESCRIPTION')"
  >
    <template #tabs>
      <div
        class="max-w-full overflow-x-auto [&_button]:px-2 sm:[&_button]:px-4"
      >
        <TabBar
          :tabs="tabs"
          :initial-active-tab="activeIndex"
          @tab-changed="selectTab"
        />
      </div>
    </template>

    <div v-if="isLoading" class="flex justify-center py-10">
      <Spinner />
    </div>
    <div
      v-else-if="hasError && !events.length"
      class="flex flex-col items-center gap-3 py-10 text-center"
    >
      <p role="alert" class="mb-0 text-sm text-n-ruby-11">
        {{ t('CRM_ACTIVITY.LOAD_ERROR') }}
      </p>
      <Button
        :label="t('CRM_ACTIVITY.RETRY')"
        variant="faded"
        size="sm"
        type="button"
        @click="load()"
      />
    </div>
    <CrmEmptyState
      v-else-if="!events.length"
      data-testid="crm-activity-empty"
      icon="i-lucide-activity"
      :title="t('CRM_ACTIVITY.EMPTY')"
    />
    <template v-else>
      <ul
        class="flex flex-col m-0 list-none border divide-y rounded-xl border-n-weak divide-n-weak"
      >
        <li
          v-for="event in events"
          :key="event.id"
          data-testid="crm-activity-row"
          class="flex items-start gap-3 px-4 py-3"
        >
          <span
            class="flex items-center justify-center rounded-lg size-8 shrink-0"
            :class="
              isFailure(event)
                ? 'bg-n-ruby-3 text-n-ruby-11'
                : 'bg-n-alpha-2 text-n-slate-11'
            "
          >
            <span :class="ICONS[event.kind] || 'i-lucide-dot'" class="size-4" />
          </span>
          <div class="flex flex-col flex-1 min-w-0 gap-1">
            <router-link
              v-if="linkOf(event)"
              :to="linkOf(event)"
              data-testid="crm-activity-title"
              class="text-sm font-medium break-words text-n-slate-12 hover:underline"
            >
              {{ title(event) }}
            </router-link>
            <span
              v-else
              data-testid="crm-activity-title"
              class="text-sm font-medium break-words text-n-slate-12"
            >
              {{ title(event) }}
            </span>
            <span
              v-if="detailLine(event) || isFailure(event)"
              data-testid="crm-activity-details"
              class="text-xs break-words text-n-slate-11"
            >
              {{ detailLine(event) }}
              <template v-if="isFailure(event)">
                <template v-if="detailLine(event)">{{ SEPARATOR }}</template>
                <span class="text-n-ruby-11">
                  {{ t('CRM_ACTIVITY.FOLLOWUP_FAILED') }}
                </span>
              </template>
            </span>
            <span
              data-testid="crm-activity-meta"
              class="text-xs break-words text-n-slate-11"
            >
              {{ metaLine(event) }}
            </span>
          </div>
        </li>
      </ul>
      <p
        v-if="hasError"
        role="alert"
        class="mt-3 mb-0 text-sm text-center text-n-ruby-11"
      >
        {{ t('CRM_ACTIVITY.LOAD_ERROR') }}
      </p>
      <div v-if="hasMore" class="flex justify-center mt-4">
        <Button
          data-testid="crm-activity-more"
          :label="t('CRM_ACTIVITY.LOAD_MORE')"
          variant="faded"
          color="slate"
          size="sm"
          type="button"
          :is-loading="isLoadingMore"
          @click="load({ more: true })"
        />
      </div>
      <p
        v-else-if="reachedLimit"
        data-testid="crm-activity-limit"
        class="mt-4 mb-0 text-xs text-center text-n-slate-11"
      >
        {{ t('CRM_ACTIVITY.END', { count: limitCount }) }}
      </p>
    </template>
  </CrmPageLayout>
</template>
