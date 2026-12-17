<script setup>
import {
  computed,
  nextTick,
  onBeforeUnmount,
  onMounted,
  ref,
  watch,
} from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute, useRouter } from 'vue-router';
import { useAlert } from 'dashboard/composables';
import { useMapGetter } from 'dashboard/composables/store';
import { useAdmin } from 'dashboard/composables/useAdmin';
import { useAccount } from 'dashboard/composables/useAccount';
import { useEmitter } from 'dashboard/composables/emitter';
import { BUS_EVENTS } from 'shared/constants/busEvents';
import CrmAttendanceAPI from 'dashboard/api/crmAttendance';
import CrmRadarAPI from 'dashboard/api/crmRadar';
import Button from 'dashboard/components-next/button/Button.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import TabBar from 'dashboard/components-next/tabbar/TabBar.vue';
import CrmPageLayout from '../components/CrmPageLayout.vue';
import CrmEmptyState from '../components/CrmEmptyState.vue';
import CrmTransferDialog from './CrmTransferDialog.vue';
import ReminderDialog from 'dashboard/components-next/ConversationReminders/ReminderDialog.vue';
import { apiErrorMessage } from '../aiAgents/helpers';

// Atendimento: "Fila" waits for a person (longest wait first), "Automático"
// is being answered by an AI, "Minhas" is assigned to me and "Atrasadas" (the
// old Radar de respostas) lists customers waiting longer than 4, 24 or 48 h.
// "Assumir" takes a conversation; "Transferir" passes mine (any, for
// administrators) on; "Lembrar" schedules a reminder on a late one.
const TABS = ['queue', 'automatic', 'mine', 'late'];
const LATE_HOURS = [4, 24, 48];
const REFRESH_MS = 30000;

const { t, locale } = useI18n();
const route = useRoute();
const router = useRouter();
const { isAdmin } = useAdmin();
const { accountScopedRoute } = useAccount();
const currentUserId = useMapGetter('getCurrentUserID');

// /crm/radar redirects here with ?tab=late, so old links keep working.
const activeIndex = ref(Math.max(TABS.indexOf(route?.query?.tab), 0));
const lateHours = ref(24);
const reminderDialog = ref(null);
const reminderConversation = ref(null);
const conversations = ref([]);
const counts = ref({});
const page = ref(1);
const hasMore = ref(false);
const isLoading = ref(true);
const isLoadingMore = ref(false);
const hasError = ref(false);
const busyId = ref(null);
const transferDialog = ref(null);

const activeTab = computed(() => TABS[activeIndex.value]);
const isLate = computed(() => activeTab.value === 'late');

const tabs = computed(() =>
  TABS.map(key => ({
    key,
    // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
    label: t(`CRM_ATTENDANCE.TABS.${key.toUpperCase()}`),
    count: counts.value[key] > 99 ? '99+' : counts.value[key],
  }))
);

const emptyTitle = computed(() =>
  // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
  t(`CRM_ATTENDANCE.EMPTY.${activeTab.value.toUpperCase()}`)
);

const lateOptions = computed(() =>
  LATE_HOURS.map(hours => ({
    hours,
    label: t('CRM_RADAR.HOURS', { hours }),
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

const timeLine = item =>
  activeTab.value === 'queue' && item.waiting_since
    ? t('CRM_ATTENDANCE.WAITING_SINCE', {
        date: formatDate(item.waiting_since),
      })
    : t('CRM_ATTENDANCE.LAST_ACTIVITY', {
        date: formatDate(item.last_activity_at),
      });

// How long the customer of a late conversation has been waiting.
const waitedFor = item => {
  const hours = Math.max(
    Math.floor((Date.now() - new Date(item.waiting_since).getTime()) / 3600000),
    0
  );
  return hours >= 48
    ? t('CRM_ATTENDANCE.LATE.DAYS', { days: Math.floor(hours / 24) })
    : t('CRM_ATTENDANCE.LATE.HOURS', { hours });
};

const reasonLabel = item =>
  // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
  t(`CRM_AI_AGENTS.REASONS.${item.ai_paused_reason.toUpperCase()}`);

const canTake = item => activeTab.value !== 'mine' && item.assignee_id === null;

const canTransfer = item =>
  activeTab.value === 'mine' ||
  isAdmin.value ||
  (isLate.value &&
    item.assignee_id !== null &&
    item.assignee_id === currentUserId.value);

const conversationRoute = item =>
  accountScopedRoute('inbox_conversation', { conversation_id: item.id });

// Only the latest request may change the list: an older answer (another tab,
// or a refresh overtaken by a newer one) is dropped.
let lastRequest = 0;

const load = async ({ quiet = false, more = false } = {}) => {
  lastRequest += 1;
  const request = lastRequest;
  const nextPage = more ? page.value + 1 : 1;
  if (more) isLoadingMore.value = true;
  else if (!quiet) isLoading.value = true;
  if (!more) hasError.value = false;
  try {
    if (isLate.value) {
      // Same endpoint and permissions as the old Radar; the tab counts keep
      // the last values of the other tabs, so no extra count query runs.
      const { data } = await CrmRadarAPI.list({
        hours: lateHours.value,
        page: nextPage,
      });
      if (request !== lastRequest) return;
      const payload = (data.payload || []).map(item => ({
        ...item,
        assignee_id: item.assignee_id ?? null,
      }));
      conversations.value = more
        ? [...conversations.value, ...payload]
        : payload;
      page.value = nextPage;
      hasMore.value = Boolean(data.next_page);
      return;
    }
    const { data } = await CrmAttendanceAPI.list({
      tab: activeTab.value,
      page: nextPage,
    });
    if (request !== lastRequest) return;
    const payload = data.payload || [];
    counts.value = data.meta?.counts || {};
    conversations.value = more ? [...conversations.value, ...payload] : payload;
    page.value = nextPage;
    hasMore.value = payload.length === (data.meta?.per_page || 25);
  } catch (error) {
    if (request !== lastRequest) return;
    if (more) useAlert(t('CRM_ATTENDANCE.LOAD_ERROR'));
    else if (!quiet) hasError.value = true;
  } finally {
    if (request === lastRequest) {
      isLoading.value = false;
      isLoadingMore.value = false;
    }
  }
};

// A quiet refresh keeps extra pages the person loaded: it only runs while
// the first page is on screen.
const refresh = () => {
  if (page.value === 1 && busyId.value === null) load({ quiet: true });
};

const take = async item => {
  busyId.value = item.id;
  try {
    await CrmAttendanceAPI.take(item.id);
    useAlert(t('CRM_ATTENDANCE.TAKEN'));
    router.push(conversationRoute(item));
  } catch (error) {
    useAlert(apiErrorMessage(error, t('CRM_ATTENDANCE.ERROR')));
    // Someone else may have taken it meanwhile.
    load({ quiet: true });
  } finally {
    busyId.value = null;
  }
};

const openTransfer = item => transferDialog.value?.open(item);

const openReminder = item => {
  reminderConversation.value = item;
  nextTick(() => reminderDialog.value?.open());
};

const selectLateHours = hours => {
  if (lateHours.value !== hours) lateHours.value = hours;
};

const selectTab = tab => {
  activeIndex.value = TABS.indexOf(tab.key);
};

let timer = null;
onMounted(() => {
  timer = setInterval(refresh, REFRESH_MS);
  window.addEventListener('focus', refresh);
});
onBeforeUnmount(() => {
  clearInterval(timer);
  window.removeEventListener('focus', refresh);
});

watch([activeIndex, lateHours], () => load(), { immediate: true });
useEmitter(BUS_EVENTS.WEBSOCKET_RECONNECT, refresh);
</script>

<template>
  <CrmPageLayout
    :title="t('CRM_ATTENDANCE.TITLE')"
    :description="t('CRM_ATTENDANCE.DESCRIPTION')"
  >
    <template #tabs>
      <div
        class="max-w-full overflow-x-auto [&_button]:px-2.5 sm:[&_button]:px-4"
      >
        <TabBar
          :tabs="tabs"
          :initial-active-tab="activeIndex"
          @tab-changed="selectTab"
        />
      </div>
    </template>

    <div
      v-if="isLate"
      data-testid="attendance-late-hours"
      class="flex flex-wrap items-center gap-2"
    >
      <span class="text-sm text-n-slate-11">{{ t('CRM_RADAR.WAIT') }}</span>
      <Button
        v-for="option in lateOptions"
        :key="option.hours"
        :data-testid="`attendance-late-${option.hours}`"
        :label="option.label"
        :variant="lateHours === option.hours ? 'solid' : 'faded'"
        :color="lateHours === option.hours ? 'blue' : 'slate'"
        :aria-pressed="lateHours === option.hours"
        size="sm"
        type="button"
        @click="selectLateHours(option.hours)"
      />
    </div>
    <div v-if="isLoading" class="flex justify-center py-10">
      <Spinner />
    </div>
    <div
      v-else-if="hasError"
      class="flex flex-col items-center gap-3 py-10 text-center"
    >
      <p role="alert" class="mb-0 text-sm text-n-ruby-11">
        {{ t('CRM_ATTENDANCE.LOAD_ERROR') }}
      </p>
      <Button
        :label="t('CRM_ATTENDANCE.RETRY')"
        variant="faded"
        size="sm"
        type="button"
        @click="load()"
      />
    </div>
    <CrmEmptyState
      v-else-if="!conversations.length"
      data-testid="attendance-empty"
      :icon="isLate ? 'i-lucide-radar' : 'i-lucide-headset'"
      :title="emptyTitle"
      :hint="isLate ? t('CRM_RADAR.EMPTY_HINT') : ''"
    />
    <div v-else class="flex flex-col gap-3">
      <ul
        class="flex flex-col m-0 list-none border divide-y rounded-xl border-n-weak divide-n-weak"
      >
        <li
          v-for="item in conversations"
          :key="item.id"
          data-testid="attendance-row"
          class="flex flex-col gap-3 px-4 py-3 sm:flex-row sm:items-start"
        >
          <div class="flex flex-col flex-1 min-w-0 gap-1 w-full">
            <router-link
              :to="conversationRoute(item)"
              data-testid="attendance-conversation"
              class="text-sm font-medium break-words text-n-slate-12 hover:underline"
            >
              #{{ item.id }} ·
              {{ item.contact_name || t('CRM_ATTENDANCE.NO_CONTACT') }}
            </router-link>
            <template v-if="isLate">
              <span
                data-testid="attendance-late-wait"
                class="text-xs break-words text-n-amber-11"
                :title="formatDate(item.waiting_since)"
              >
                {{ waitedFor(item) }} ·
                {{
                  t('CRM_ATTENDANCE.LATE.SINCE', {
                    date: formatDate(item.waiting_since),
                  })
                }}
              </span>
              <span
                data-testid="attendance-late-assignee"
                class="text-xs break-words text-n-slate-11"
              >
                {{
                  item.assignee_name
                    ? t('CRM_ATTENDANCE.LATE.ASSIGNEE', {
                        name: item.assignee_name,
                      })
                    : t('CRM_RADAR.UNASSIGNED')
                }}
              </span>
            </template>
            <span v-else class="text-xs break-words text-n-slate-11">
              {{ item.inbox_name }}
              <template v-if="item.team_name">
                · {{ item.team_name }}
              </template>
              · {{ timeLine(item) }}
            </span>
            <span
              v-if="item.contact_owner_name"
              data-testid="attendance-owner"
              class="text-xs break-words text-n-slate-11"
            >
              {{
                item.contact_owned_by_me
                  ? t('CRM_ATTENDANCE.YOUR_CONTACT')
                  : t('CRM_ATTENDANCE.OWNER', { name: item.contact_owner_name })
              }}
            </span>
            <p
              v-if="item.preview"
              data-testid="attendance-preview"
              class="mb-0 text-sm break-words text-n-slate-12"
            >
              {{ item.preview }}
            </p>
            <span
              v-if="item.ai_paused_reason && activeTab === 'queue'"
              data-testid="attendance-ai-passed"
              class="text-xs break-words text-n-amber-11"
            >
              {{ t('CRM_ATTENDANCE.AI_PASSED', { reason: reasonLabel(item) }) }}
            </span>
          </div>
          <div class="flex flex-wrap items-center gap-2 sm:shrink-0">
            <Button
              v-if="isLate"
              data-testid="attendance-remind"
              :label="t('CRM_REMINDERS.RADAR_ACTION')"
              icon="i-lucide-alarm-clock"
              variant="faded"
              color="slate"
              size="sm"
              type="button"
              :disabled="busyId !== null"
              @click="openReminder(item)"
            />
            <Button
              v-if="canTake(item)"
              data-testid="attendance-take"
              :label="t('CRM_ATTENDANCE.TAKE')"
              size="sm"
              type="button"
              :is-loading="busyId === item.id"
              :disabled="busyId !== null"
              @click="take(item)"
            />
            <Button
              v-if="canTransfer(item)"
              data-testid="attendance-transfer"
              :label="t('CRM_ATTENDANCE.TRANSFER')"
              variant="faded"
              color="slate"
              size="sm"
              type="button"
              :disabled="busyId !== null"
              @click="openTransfer(item)"
            />
          </div>
        </li>
      </ul>
      <div v-if="hasMore" class="flex justify-center">
        <Button
          data-testid="attendance-load-more"
          :label="t('CRM_ATTENDANCE.LOAD_MORE')"
          variant="faded"
          color="slate"
          size="sm"
          type="button"
          :is-loading="isLoadingMore"
          @click="load({ more: true })"
        />
      </div>
    </div>
    <CrmTransferDialog
      ref="transferDialog"
      @transferred="load({ quiet: true })"
      @failed="load({ quiet: true })"
    />
    <ReminderDialog
      ref="reminderDialog"
      :conversation-id="reminderConversation?.id || ''"
      :inbox-id="reminderConversation?.inbox_id"
    />
  </CrmPageLayout>
</template>
