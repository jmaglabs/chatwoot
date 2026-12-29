<script setup>
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAccount } from 'dashboard/composables/useAccount';
import { useAlert } from 'dashboard/composables';
import { useEmitter } from 'dashboard/composables/emitter';
import { useStore } from 'dashboard/composables/store';
import { usePolicy } from 'dashboard/composables/usePolicy';
import { ATTENDANCE_PERMISSIONS } from 'dashboard/constants/permissions';
import { BUS_EVENTS } from 'shared/constants/busEvents';
import SupportCasesAPI from 'dashboard/api/supportCases';
import Button from 'dashboard/components-next/button/Button.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import TextArea from 'dashboard/components-next/textarea/TextArea.vue';
import CardLayout from 'dashboard/components-next/CardLayout.vue';
import CrmPageLayout from './components/CrmPageLayout.vue';
import CaseReplyForm from './components/CaseReplyForm.vue';
import CaseHistory from './components/CaseHistory.vue';
import { apiErrorMessage } from './aiAgents/helpers';

// A case the AI agent opened, inside Atendimento: what the team
// must do, "Assumir" while nobody took it, the answer the AI takes to the
// customer and its history. While that message is on its way, or the customer
// has to answer, the case waits and there is nothing to fill in. The support
// triage pilot keeps its single answer, sent as it is to the test contact.
const { t } = useI18n();
const store = useStore();
const { accountId, route, accountScopedRoute } = useAccount();
const { can } = usePolicy();
const item = ref(null);
const canReply = computed(() => can('conversation_reply'));
const canRetry = computed(() => canReply.value && item.value?.can_retry);
const resolution = ref('');
const loading = ref(false);
const saving = ref(false);
const error = ref('');
const caseId = computed(() => route.params.caseId);

const statusLine = computed(() => {
  if (!item.value) return '';
  if (item.value.status === 'resolved' && item.value.resolved_by_name) {
    return t('CRM_CASES.RESOLVED_BY', { name: item.value.resolved_by_name });
  }
  if (item.value.status === 'acknowledged' && item.value.acknowledged_by_name) {
    return t('CRM_CASES.TAKEN_BY', { name: item.value.acknowledged_by_name });
  }
  return item.value.status === 'open' ? t('CRM_CASES.NOT_TAKEN') : '';
});

const events = computed(() => item.value?.events || []);
const lastEvent = computed(() => events.value.at(-1));
const attention = computed(() => item.value?.attention);
const waitingOn = computed(() => item.value?.waiting_on);
const isPartial = computed(
  () => lastEvent.value?.delivery_status === 'partial'
);

watch(
  [accountId, caseId],
  async ([, id], _, onCleanup) => {
    let active = true;
    onCleanup(() => {
      active = false;
    });
    item.value = null;
    resolution.value = '';
    error.value = '';
    loading.value = !!id;
    if (!id) return;
    try {
      const { data } = await SupportCasesAPI.show(id);
      if (active) item.value = data;
    } catch {
      if (active) error.value = t('CRM_CASES.LOAD');
    } finally {
      if (active) loading.value = false;
    }
  },
  { immediate: true }
);

// Quiet: keeps what the person is typing.
async function refresh() {
  const id = caseId.value;
  if (!id || !item.value) return;
  try {
    const { data } = await SupportCasesAPI.show(id);
    if (caseId.value === id && !saving.value) item.value = data;
  } catch {
    // The page keeps what it has; the next event tries again.
  }
}

useEmitter(BUS_EVENTS.CRM_SUPPORT_CASE_UPDATED, data => {
  if (String(data?.support_case?.id) === String(caseId.value)) refresh();
});
useEmitter(BUS_EVENTS.WEBSOCKET_RECONNECT, refresh);

async function send(request, errorKey, message) {
  if (saving.value) return;
  const location = route.fullPath;
  saving.value = true;
  error.value = '';
  try {
    const { data } = await request();
    if (route.fullPath !== location) return;
    item.value = data;
    store.dispatch('crmAlerts/fetchSummary');
    if (message) useAlert(message);
  } catch (failure) {
    if (route.fullPath === location) {
      error.value = apiErrorMessage(failure, t(errorKey));
      // The case may have changed meanwhile (answered by someone else).
      refresh();
    }
  } finally {
    saving.value = false;
  }
}

const take = () =>
  send(() => SupportCasesAPI.acknowledge(caseId.value), 'CRM_CASES.TAKE_ERROR');

const resolve = () =>
  send(
    () => SupportCasesAPI.resolve(caseId.value, resolution.value.trim()),
    'CRM_CASES.RESOLVE_ERROR'
  );

const reply = params =>
  send(
    () => SupportCasesAPI.reply(caseId.value, params),
    'CRM_CASES.RESOLVE_ERROR',
    // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
    t(`CRM_CASES.REPLY.DONE.${params.outcome.toUpperCase()}`)
  );

const retryReply = () =>
  send(
    () => SupportCasesAPI.retryReply(caseId.value),
    'CRM_CASES.RESOLVE_ERROR'
  );

const stopWaiting = () =>
  send(
    () => SupportCasesAPI.stopWaiting(caseId.value),
    'CRM_CASES.RESOLVE_ERROR'
  );
</script>

<template>
  <CrmPageLayout
    :title="item ? item.title : ''"
    :back-url="
      can(ATTENDANCE_PERMISSIONS)
        ? accountScopedRoute(
            'crm_attendance',
            {},
            { tab: 'guidance', type: 'case' }
          )
        : ''
    "
    :back-label="t('CRM_CASES.BACK')"
  >
    <template v-if="item" #meta>
      <div class="flex flex-wrap items-center gap-2 text-sm">
        <span
          class="inline-flex items-center gap-1 px-2 py-0.5 rounded-md text-xs font-medium bg-n-iris-3 text-n-iris-11"
        >
          <span class="i-lucide-clipboard-list size-3.5" />
          {{ t('CRM_ALERTS.TYPES.CASE') }}
        </span>
        <RouterLink
          :to="
            accountScopedRoute('inbox_conversation', {
              conversation_id: item.conversation_id,
            })
          "
          class="text-n-blue-11 hover:underline"
        >
          {{ t('CRM_CASES.CONVERSATION', { id: item.conversation_id }) }}
        </RouterLink>
        <span
          v-if="statusLine"
          data-testid="case-status"
          class="text-n-slate-11"
        >
          {{ statusLine }}
        </span>
      </div>
    </template>
    <template v-if="item && item.status === 'open'" #actions>
      <Button
        data-testid="case-take"
        :label="t('CRM_ALERTS.ATTEND')"
        size="sm"
        type="button"
        :is-loading="saving"
        :disabled="saving"
        @click="take"
      />
    </template>
    <Spinner v-if="loading" class="self-center" />
    <p v-if="error" role="alert" class="mb-0 text-sm text-n-ruby-11">
      {{ error }}
    </p>
    <template v-if="item">
      <section
        v-if="attention || (waitingOn && !item.resolved_at)"
        data-testid="case-notice"
        class="flex flex-col gap-3 px-6 py-4 rounded-xl"
        :class="attention ? 'bg-n-amber-3' : 'bg-n-alpha-2'"
      >
        <div class="flex flex-col gap-1">
          <h2 class="mb-0 text-sm font-medium break-words text-n-slate-12">
            <template v-if="attention === 'not_sent'">
              {{
                isPartial
                  ? t('CRM_CASES.NOTICE.PARTIAL')
                  : t('CRM_CASES.NOTICE.NOT_SENT')
              }}
            </template>
            <template v-else-if="attention === 'customer_added'">
              {{ t('CRM_CASES.NOTICE.CUSTOMER_ADDED') }}
            </template>
            <template v-else-if="attention">
              {{ t('CRM_CASES.NOTICE.CUSTOMER_ANSWERED') }}
            </template>
            <template v-else-if="waitingOn === 'delivery'">
              {{ t('CRM_CASES.NOTICE.WAITING_DELIVERY') }}
            </template>
            <template v-else>
              {{ t('CRM_CASES.NOTICE.WAITING_CUSTOMER') }}
            </template>
          </h2>
          <p
            class="mb-0 text-sm whitespace-pre-wrap break-words text-n-slate-12"
          >
            <template v-if="attention === 'not_sent'">
              {{ lastEvent?.delivery_message }}
            </template>
            <template v-else-if="attention">
              {{ lastEvent?.content }}
            </template>
            <template v-else-if="waitingOn === 'delivery'">
              {{ t('CRM_CASES.NOTICE.WAITING_DELIVERY_HELP') }}
            </template>
            <template v-else>
              {{ t('CRM_CASES.NOTICE.WAITING_CUSTOMER_HELP') }}
            </template>
          </p>
        </div>
        <div
          v-if="canRetry || waitingOn === 'customer'"
          class="flex flex-wrap gap-2"
        >
          <Button
            v-if="canRetry"
            data-testid="case-retry"
            :label="t('CRM_CASES.RETRY')"
            size="sm"
            type="button"
            :is-loading="saving"
            :disabled="saving"
            @click="retryReply"
          />
          <Button
            v-if="waitingOn === 'customer'"
            data-testid="case-stop-waiting"
            :label="t('CRM_CASES.NOTICE.STOP_WAITING')"
            variant="faded"
            color="slate"
            size="sm"
            type="button"
            :is-loading="saving"
            :disabled="saving"
            @click="stopWaiting"
          />
        </div>
      </section>
      <CardLayout>
        <h2 class="mb-0 text-heading-3 text-n-slate-12">
          {{ t('CRM_CASES.DETAILS') }}
        </h2>
        <p
          class="mb-0 whitespace-pre-wrap break-words text-body-main text-n-slate-12"
        >
          {{ item.details }}
        </p>
      </CardLayout>
      <CardLayout
        v-if="canReply && !item.pilot_origin && !item.resolved_at && !waitingOn"
      >
        <CaseReplyForm
          :key="events.length"
          :block="item.delivery_block"
          :is-saving="saving"
          @submit="reply"
        />
      </CardLayout>
      <CardLayout v-if="!item.pilot_origin && events.length">
        <h2 class="mb-0 text-heading-3 text-n-slate-12">
          {{ t('CRM_CASES.HISTORY.TITLE') }}
        </h2>
        <CaseHistory :events="events" />
      </CardLayout>
      <CardLayout
        v-if="item.pilot_origin || (item.resolved_at && !events.length)"
      >
        <template v-if="item.resolved_at">
          <h2 class="mb-0 text-heading-3 text-n-slate-12">
            {{
              t(
                item.pilot_origin
                  ? 'CRM_CASES.PILOT_RESPONSE'
                  : 'CRM_CASES.RESOLUTION'
              )
            }}
          </h2>
          <p
            class="mb-0 whitespace-pre-wrap break-words text-body-main text-n-slate-12"
          >
            {{ item.resolution }}
          </p>
        </template>
        <form v-else class="flex flex-col gap-4" @submit.prevent="resolve">
          <TextArea
            v-model="resolution"
            :label="t('CRM_CASES.RESOLUTION')"
            :max-length="4000"
            show-character-count
            auto-height
            min-height="6rem"
          />
          <Button
            type="submit"
            class="self-start"
            :disabled="saving || !resolution.trim()"
            :is-loading="saving"
            :label="t('CRM_CASES.PILOT_RESOLVE')"
          />
        </form>
      </CardLayout>
    </template>
  </CrmPageLayout>
</template>
