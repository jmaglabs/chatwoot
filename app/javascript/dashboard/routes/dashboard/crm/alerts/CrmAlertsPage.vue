<script setup>
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRouter } from 'vue-router';
import { useAlert } from 'dashboard/composables';
import { useAccount } from 'dashboard/composables/useAccount';
import { useEmitter } from 'dashboard/composables/emitter';
import { useMapGetter, useStore } from 'dashboard/composables/store';
import { BUS_EVENTS } from 'shared/constants/busEvents';
import CrmAiAgentsAPI from 'dashboard/api/crmAiAgents';
import Button from 'dashboard/components-next/button/Button.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import TabBar from 'dashboard/components-next/tabbar/TabBar.vue';
import CrmPageLayout from '../components/CrmPageLayout.vue';
import CrmEmptyState from '../components/CrmEmptyState.vue';
import { apiErrorMessage } from '../aiAgents/helpers';

// Central de alertas: conversations the AI agents passed to people. "New"
// waits for someone; "Attending" has a person on it (the AI stays quiet until
// it is given back); "History" lists the ones already given back to the AI.
const { t, locale } = useI18n();
const router = useRouter();
const store = useStore();
const { accountScopedRoute } = useAccount();
const summary = useMapGetter('crmAlerts/getSummary');

const TABS = [
  { key: 'open', statuses: ['open'] },
  { key: 'acknowledged', statuses: ['acknowledged'] },
  { key: 'released', statuses: ['released'] },
];

const activeIndex = ref(0);
const alerts = ref([]);
const isLoading = ref(true);
const hasError = ref(false);
const busyId = ref(null);

const activeTab = computed(() => TABS[activeIndex.value]);

const tabs = computed(() =>
  TABS.map(tab => ({
    key: tab.key,
    // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
    label: t(`CRM_ALERTS.TABS.${tab.key.toUpperCase()}`),
    count: tab.key === 'released' ? undefined : summary.value[tab.key],
  }))
);

const dateFormat = computed(
  () =>
    new Intl.DateTimeFormat(locale.value.replace('_', '-'), {
      dateStyle: 'short',
      timeStyle: 'short',
    })
);

const emptyTitle = computed(() =>
  // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
  t(`CRM_ALERTS.EMPTY.${activeTab.value.key.toUpperCase()}`)
);

const formatDate = value =>
  value ? dateFormat.value.format(new Date(value)) : '';

// Only the latest request may change the list: an older answer (another tab,
// or a refresh overtaken by a newer one) is dropped.
let lastRequest = 0;

const load = async ({ quiet = false } = {}) => {
  lastRequest += 1;
  const request = lastRequest;
  if (!quiet) isLoading.value = true;
  hasError.value = false;
  try {
    const { data } = await CrmAiAgentsAPI.getHandoffs({
      status: activeTab.value.statuses,
    });
    if (request !== lastRequest) return;
    alerts.value = data.payload || [];
  } catch (error) {
    if (request === lastRequest) hasError.value = true;
  } finally {
    if (request === lastRequest) isLoading.value = false;
  }
};

const refreshAll = () => {
  store.dispatch('crmAlerts/fetchSummary');
  load({ quiet: true });
};

const conversationRoute = alert =>
  accountScopedRoute('inbox_conversation', {
    conversation_id: alert.conversation_id,
  });

const reasonLabel = alert =>
  // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
  t(`CRM_AI_AGENTS.REASONS.${alert.reason.toUpperCase()}`);

const statusLine = alert => {
  if (alert.status === 'released') {
    return alert.released_by_name
      ? t('CRM_ALERTS.GIVEN_BACK_BY', {
          name: alert.released_by_name,
          date: formatDate(alert.released_at),
        })
      : t('CRM_ALERTS.GIVEN_BACK_ON_RESOLVE', {
          date: formatDate(alert.released_at),
        });
  }
  if (alert.status === 'acknowledged' && alert.acknowledged_by_name) {
    return t('CRM_ALERTS.ATTENDED_BY', {
      name: alert.acknowledged_by_name,
      date: formatDate(alert.acknowledged_at),
    });
  }
  return alert.assignee_name
    ? t('CRM_ALERTS.ASSIGNED_TO', { name: alert.assignee_name })
    : t('CRM_ALERTS.UNASSIGNED');
};

const runAction = async (alert, request, message) => {
  busyId.value = alert.id;
  try {
    await request(alert.id);
    alerts.value = alerts.value.filter(item => item.id !== alert.id);
    store.dispatch('crmAlerts/fetchSummary');
    useAlert(message);
    return true;
  } catch (error) {
    useAlert(apiErrorMessage(error, t('CRM_ALERTS.ERROR')));
    // The alert may have changed meanwhile (given back, taken by someone).
    refreshAll();
    return false;
  } finally {
    busyId.value = null;
  }
};

const attend = async alert => {
  const done = await runAction(
    alert,
    id => CrmAiAgentsAPI.acknowledgeHandoff(id),
    t('CRM_ALERTS.ATTENDED')
  );
  if (done) router.push(conversationRoute(alert));
};

const giveBack = alert =>
  runAction(
    alert,
    id => CrmAiAgentsAPI.resolveHandoff(id),
    t('CRM_AI_AGENTS.HANDOFFS.GIVEN_BACK')
  );

const selectTab = tab => {
  activeIndex.value = TABS.findIndex(item => item.key === tab.key);
};

watch(activeIndex, () => load(), { immediate: true });
useEmitter(BUS_EVENTS.CRM_AI_HANDOFF_UPDATED, refreshAll);
useEmitter(BUS_EVENTS.WEBSOCKET_RECONNECT, refreshAll);
</script>

<template>
  <CrmPageLayout
    :title="t('CRM_ALERTS.TITLE')"
    :description="t('CRM_ALERTS.DESCRIPTION')"
  >
    <template #tabs>
      <div class="max-w-full overflow-x-auto">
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
      v-else-if="hasError"
      class="flex flex-col items-center gap-3 py-10 text-center"
    >
      <p role="alert" class="mb-0 text-sm text-n-ruby-11">
        {{ t('CRM_ALERTS.LOAD_ERROR') }}
      </p>
      <Button
        :label="t('CRM_AI_AGENTS.RETRY')"
        variant="faded"
        size="sm"
        type="button"
        @click="load()"
      />
    </div>
    <CrmEmptyState
      v-else-if="!alerts.length"
      data-testid="crm-alerts-empty"
      icon="i-lucide-bell-ring"
      :title="emptyTitle"
    />
    <ul
      v-else
      class="flex flex-col m-0 list-none border divide-y rounded-xl border-n-weak divide-n-weak"
    >
      <li
        v-for="alert in alerts"
        :key="alert.id"
        data-testid="crm-alert-row"
        class="flex flex-wrap items-start gap-3 px-4 py-3"
      >
        <span
          class="flex items-center justify-center rounded-lg size-8 shrink-0"
          :class="
            alert.status === 'open'
              ? 'bg-n-amber-3 text-n-amber-11'
              : 'bg-n-alpha-2 text-n-slate-11'
          "
        >
          <span
            :class="
              alert.status === 'open' ? 'i-lucide-bell-ring' : 'i-lucide-bell'
            "
            class="size-4"
          />
        </span>
        <div class="flex flex-col flex-1 min-w-0 gap-1">
          <router-link
            :to="conversationRoute(alert)"
            data-testid="crm-alert-conversation"
            class="text-sm font-medium break-words text-n-slate-12 hover:underline"
          >
            #{{ alert.conversation_id }} ·
            {{ alert.contact_name || t('CRM_ALERTS.NO_CONTACT') }}
          </router-link>
          <span class="text-xs break-words text-n-slate-11">
            {{ reasonLabel(alert) }}
            <template v-if="alert.agent_name">
              · {{ alert.agent_name }}
            </template>
            <template v-if="alert.inbox_name">
              · {{ alert.inbox_name }}
            </template>
            · {{ formatDate(alert.created_at) }}
          </span>
          <p
            v-if="alert.summary"
            data-testid="crm-alert-summary"
            class="mb-0 text-sm break-words whitespace-pre-line text-n-slate-12"
          >
            {{ alert.summary }}
          </p>
          <span data-testid="crm-alert-status" class="text-xs text-n-slate-11">
            {{ statusLine(alert) }}
          </span>
        </div>
        <div
          v-if="alert.status !== 'released'"
          class="flex flex-wrap items-center gap-2 ms-11 sm:ms-0"
        >
          <Button
            v-if="alert.status === 'open'"
            data-testid="crm-alert-attend"
            :label="t('CRM_ALERTS.ATTEND')"
            size="sm"
            type="button"
            :is-loading="busyId === alert.id"
            :disabled="busyId !== null"
            @click="attend(alert)"
          />
          <Button
            data-testid="crm-alert-give-back"
            :label="t('CRM_AI_AGENTS.HANDOFFS.GIVE_BACK')"
            variant="faded"
            color="slate"
            size="sm"
            type="button"
            :disabled="busyId !== null"
            @click="giveBack(alert)"
          />
        </div>
      </li>
    </ul>
  </CrmPageLayout>
</template>
