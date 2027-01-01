<script setup>
import { computed, onBeforeUnmount, onMounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { useAccount } from 'dashboard/composables/useAccount';
import { useAdmin } from 'dashboard/composables/useAdmin';
import { useMessageFormatter } from 'shared/composables/useMessageFormatter';
import { useMapGetter } from 'dashboard/composables/store';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';
import { copyTextToClipboard } from 'shared/helpers/clipboard';
import CrmAiDeliveriesAPI from 'dashboard/api/crmAiDeliveries';
import Button from 'dashboard/components-next/button/Button.vue';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import ScreenTabs from 'dashboard/components-next/screenTabs/ScreenTabs.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import AiSetupWarning from '../components/AiSetupWarning.vue';
import CrmPageLayout from '../../components/CrmPageLayout.vue';
import { formatUsd } from '../../../settings/crmAi/helpers';
import { ROUTES as AI_TEAM_ROUTES, imagesAsLinks } from '../../aiTeam/helpers';
import {
  errorKey,
  isPending,
  mergeDeliveries,
  toLocaleTag,
} from '../deliveryHelpers';

// Entregas: what the AI agents were asked for (by the Agente geral or a
// routine) and what they handed in. Nothing is published or sent: a person
// reads, copies and uses it.
const POLL_MS = 5000;
const STATUS_CLASSES = {
  queued: 'bg-n-slate-3 text-n-slate-11',
  running: 'bg-n-blue-3 text-n-blue-11',
  done: 'bg-n-teal-3 text-n-teal-11',
  failed: 'bg-n-ruby-3 text-n-ruby-11',
};

const { t, locale } = useI18n();
const { accountId, accountScopedRoute } = useAccount();
const isFeatureEnabled = useMapGetter('accounts/isFeatureEnabledonAccount');
const { isAdmin } = useAdmin();
const { formatMessage } = useMessageFormatter();

const deliveries = ref([]);
const meta = ref(null);
const page = ref(1);
const isLoading = ref(true);
const hasError = ref(false);
const isLoadingMore = ref(false);
const openId = ref(null);
const busyId = ref(null);
const removing = ref(null);
const removeDialog = ref(null);
let pollTimer = null;
let isGone = false;

const hasMore = computed(
  () => meta.value && deliveries.value.length < meta.value.count
);
// The goals are a page of the CRM funnels.
const hasGoals = computed(() =>
  isFeatureEnabled.value(accountId.value, FEATURE_FLAGS.CRM_FUNNELS)
);
const money = cents => formatUsd(cents, locale.value);
// The agents write in Markdown; "Copiar" keeps the text as written.
const html = content => imagesAsLinks(formatMessage(content, false, false));
const dateOf = seconds =>
  new Intl.DateTimeFormat(toLocaleTag(locale.value), {
    dateStyle: 'short',
    timeStyle: 'short',
  }).format(new Date(seconds * 1000));
const statusLabel = status =>
  // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
  t(`CRM_AI_DELIVERIES.STATUS.${status.toUpperCase()}`);
// eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
const errorText = code => t(errorKey(code));

const stopPolling = () => {
  if (pollTimer) clearTimeout(pollTimer);
  pollTimer = null;
};

// While an agent is writing, the latest deliveries are read again.
function schedulePoll() {
  stopPolling();
  if (isGone || !deliveries.value.some(isPending)) return;
  pollTimer = setTimeout(async () => {
    try {
      const { data } = await CrmAiDeliveriesAPI.get(1);
      deliveries.value = mergeDeliveries(deliveries.value, data.payload);
      meta.value = data.meta;
    } catch (error) {
      // Tries again on the next round.
    }
    schedulePoll();
  }, POLL_MS);
}

const load = async () => {
  isLoading.value = true;
  hasError.value = false;
  try {
    const { data } = await CrmAiDeliveriesAPI.get(1);
    deliveries.value = data.payload;
    meta.value = data.meta;
    page.value = 1;
    schedulePoll();
  } catch (error) {
    hasError.value = true;
  } finally {
    isLoading.value = false;
  }
};

const loadMore = async () => {
  isLoadingMore.value = true;
  try {
    const { data } = await CrmAiDeliveriesAPI.get(page.value + 1);
    const known = new Set(deliveries.value.map(item => item.id));
    deliveries.value = [
      ...deliveries.value,
      ...data.payload.filter(item => !known.has(item.id)),
    ];
    meta.value = data.meta;
    page.value += 1;
  } catch (error) {
    useAlert(t('CRM_AI_DELIVERIES.ACTION_ERROR'));
  } finally {
    isLoadingMore.value = false;
  }
};

const toggle = id => {
  openId.value = openId.value === id ? null : id;
};

const copy = async delivery => {
  await copyTextToClipboard(delivery.content);
  useAlert(t('CRM_AI_DELIVERIES.COPIED'));
};

const askAgain = async delivery => {
  busyId.value = delivery.id;
  try {
    const { data } = await CrmAiDeliveriesAPI.retry(delivery.id);
    deliveries.value = mergeDeliveries(deliveries.value, [data]);
    schedulePoll();
  } catch (error) {
    useAlert(
      error?.response?.data?.message || t('CRM_AI_DELIVERIES.ACTION_ERROR')
    );
  } finally {
    busyId.value = null;
  }
};

const confirmRemove = delivery => {
  removing.value = delivery;
  removeDialog.value.open();
};

const remove = async () => {
  const { id } = removing.value;
  removeDialog.value.close();
  try {
    await CrmAiDeliveriesAPI.delete(id);
    deliveries.value = deliveries.value.filter(item => item.id !== id);
    meta.value = { ...meta.value, count: meta.value.count - 1 };
  } catch (error) {
    useAlert(t('CRM_AI_DELIVERIES.ACTION_ERROR'));
  }
};

onMounted(load);
onBeforeUnmount(() => {
  isGone = true;
  stopPolling();
});
</script>

<template>
  <CrmPageLayout
    :title="t('CRM_AI_DELIVERIES.TITLE')"
    :description="t('CRM_AI_DELIVERIES.DESCRIPTION')"
  >
    <template #tabs>
      <ScreenTabs group="agents" />
    </template>

    <AiSetupWarning />

    <div v-if="isLoading" class="flex justify-center py-10">
      <Spinner />
    </div>
    <div
      v-else-if="hasError"
      class="flex flex-col items-center gap-3 py-10 text-center"
    >
      <p role="alert" class="mb-0 text-sm text-n-ruby-11">
        {{ t('CRM_AI_DELIVERIES.LOAD_ERROR') }}
      </p>
      <Button
        :label="t('CRM_AI_DELIVERIES.RETRY')"
        variant="faded"
        size="sm"
        type="button"
        @click="load"
      />
    </div>
    <template v-else>
      <section
        class="flex flex-col min-w-0 gap-3 p-4 rounded-xl outline outline-1 -outline-offset-1 outline-n-weak bg-n-solid-1"
        data-testid="general-agent"
      >
        <div class="flex flex-col min-w-0 gap-1">
          <div class="flex flex-wrap items-center gap-2">
            <h2 class="mb-0 text-sm font-medium text-n-slate-12">
              {{ t('CRM_AI_DELIVERIES.GENERAL.TITLE') }}
            </h2>
            <span
              class="px-2 py-0.5 text-xs rounded-full"
              :class="
                meta.general_agent_on
                  ? 'bg-n-teal-3 text-n-teal-11'
                  : 'bg-n-slate-3 text-n-slate-11'
              "
              data-testid="general-agent-state"
            >
              {{
                meta.general_agent_on
                  ? t('CRM_AI_DELIVERIES.GENERAL.ON')
                  : t('CRM_AI_DELIVERIES.GENERAL.OFF')
              }}
            </span>
          </div>
          <p class="mb-0 text-sm break-words text-n-slate-11">
            {{ t('CRM_AI_DELIVERIES.GENERAL.HELP') }}
          </p>
          <p
            v-if="!isAdmin"
            class="mb-0 text-xs break-words text-n-slate-11"
            data-testid="general-agent-admin-only"
          >
            {{ t('CRM_AI_DELIVERIES.GENERAL.ADMIN_ONLY') }}
          </p>
        </div>
        <div v-if="isAdmin" class="flex flex-wrap gap-2">
          <RouterLink
            v-if="meta.general_agent_on"
            :to="
              accountScopedRoute(
                AI_TEAM_ROUTES.CENTRAL,
                {},
                { agente: 'coordinator' }
              )
            "
            data-testid="general-agent-talk"
          >
            <Button
              :label="t('CRM_AI_DELIVERIES.GENERAL.TALK')"
              icon="i-lucide-message-square"
              size="sm"
              type="button"
            />
          </RouterLink>
          <RouterLink
            v-else
            :to="accountScopedRoute(AI_TEAM_ROUTES.SETTINGS)"
            data-testid="general-agent-turn-on"
          >
            <Button
              :label="t('CRM_AI_DELIVERIES.GENERAL.TURN_ON')"
              icon="i-lucide-power"
              size="sm"
              type="button"
            />
          </RouterLink>
          <RouterLink
            v-if="hasGoals"
            :to="accountScopedRoute('crm_goals')"
            data-testid="general-agent-goals"
          >
            <Button
              :label="t('CRM_AI_DELIVERIES.GENERAL.GOALS')"
              icon="i-lucide-target"
              variant="faded"
              color="slate"
              size="sm"
              type="button"
            />
          </RouterLink>
        </div>
      </section>

      <p
        class="mb-0 text-sm break-words text-n-slate-11"
        data-testid="deliveries-spent"
      >
        {{
          t('CRM_AI_DELIVERIES.SPENT', {
            deliveries: money(meta.deliveries_cents),
          })
        }}
        {{
          meta.budget_cents === null
            ? t('CRM_AI_DELIVERIES.ACCOUNT_SPENT_NO_LIMIT', {
                spent: money(meta.spent_cents),
              })
            : t('CRM_AI_DELIVERIES.ACCOUNT_SPENT', {
                spent: money(meta.spent_cents),
                budget: money(meta.budget_cents),
              })
        }}
      </p>

      <p
        v-if="!deliveries.length"
        class="p-6 mb-0 text-sm text-center break-words border border-dashed rounded-xl border-n-strong text-n-slate-11"
        data-testid="deliveries-empty"
      >
        {{ t('CRM_AI_DELIVERIES.EMPTY') }}
      </p>
      <ul v-else class="flex flex-col gap-3 p-0 m-0 list-none">
        <li
          v-for="delivery in deliveries"
          :key="delivery.id"
          class="flex flex-col min-w-0 gap-2 p-4 rounded-xl outline outline-1 -outline-offset-1 outline-n-weak bg-n-solid-1"
          data-testid="delivery"
        >
          <div class="flex flex-wrap items-center gap-2">
            <h3
              class="min-w-0 mb-0 text-sm font-medium [overflow-wrap:anywhere] text-n-slate-12"
            >
              {{ delivery.title }}
            </h3>
            <span
              class="px-2 py-0.5 text-xs rounded-full"
              :class="STATUS_CLASSES[delivery.status]"
              data-testid="delivery-status"
            >
              {{ statusLabel(delivery.status) }}
            </span>
            <span
              v-if="delivery.routine_id"
              class="px-2 py-0.5 text-xs rounded-full bg-n-alpha-2 text-n-slate-11"
            >
              {{ t('CRM_AI_DELIVERIES.ROUTINE') }}
            </span>
          </div>
          <p class="mb-0 text-xs [overflow-wrap:anywhere] text-n-slate-11">
            {{ delivery.agent_name }} · {{ dateOf(delivery.created_at) }}
            <template v-if="delivery.cost_cents">
              · {{ money(delivery.cost_cents) }}
            </template>
          </p>
          <p
            v-if="delivery.status === 'failed'"
            class="mb-0 text-sm break-words text-n-ruby-11"
          >
            {{ errorText(delivery.error_code) }}
          </p>
          <div v-if="openId === delivery.id" class="flex flex-col gap-2">
            <div class="flex flex-col min-w-0 gap-1">
              <span class="text-xs font-medium text-n-slate-11">
                {{ t('CRM_AI_DELIVERIES.REQUEST') }}
              </span>
              <p
                class="mb-0 text-sm whitespace-pre-wrap [overflow-wrap:anywhere] text-n-slate-11"
              >
                {{ delivery.request }}
              </p>
            </div>
            <div v-if="delivery.content" class="flex flex-col min-w-0 gap-1">
              <span class="text-xs font-medium text-n-slate-11">
                {{ t('CRM_AI_DELIVERIES.CONTENT') }}
              </span>
              <div
                v-dompurify-html="html(delivery.content)"
                class="p-3 overflow-x-auto text-sm rounded-lg [overflow-wrap:anywhere] bg-n-alpha-1 text-n-slate-12 [&_p]:m-0 [&_p+p]:mt-2 [&_ul]:my-1 [&_ul]:ps-4 [&_ul]:list-disc [&_ol]:my-1 [&_ol]:ps-4 [&_ol]:list-decimal [&_h1]:mt-3 [&_h1]:mb-1 [&_h1]:text-sm [&_h2]:mt-3 [&_h2]:mb-1 [&_h2]:text-sm [&_h3]:mt-3 [&_h3]:mb-1 [&_h3]:text-sm [&_table]:my-2 [&_td]:p-1 [&_td]:align-top [&_td]:[overflow-wrap:normal] [&_th]:[overflow-wrap:normal] [&_th]:p-1 [&_th]:text-start [&_td]:border [&_th]:border [&_td]:border-n-weak [&_th]:border-n-weak"
                data-testid="delivery-content"
              />
            </div>
          </div>
          <div class="flex flex-wrap gap-2">
            <Button
              :label="
                openId === delivery.id
                  ? t('CRM_AI_DELIVERIES.HIDE')
                  : t('CRM_AI_DELIVERIES.SHOW')
              "
              :icon="
                openId === delivery.id
                  ? 'i-lucide-chevron-up'
                  : 'i-lucide-chevron-down'
              "
              variant="faded"
              size="sm"
              type="button"
              data-testid="delivery-toggle"
              :aria-expanded="openId === delivery.id"
              @click="toggle(delivery.id)"
            />
            <Button
              v-if="delivery.content"
              :label="t('CRM_AI_DELIVERIES.COPY')"
              icon="i-lucide-copy"
              variant="faded"
              color="slate"
              size="sm"
              type="button"
              data-testid="delivery-copy"
              @click="copy(delivery)"
            />
            <Button
              v-if="delivery.status === 'failed'"
              :label="t('CRM_AI_DELIVERIES.ASK_AGAIN')"
              icon="i-lucide-rotate-ccw"
              variant="faded"
              color="slate"
              size="sm"
              type="button"
              data-testid="delivery-retry"
              :is-loading="busyId === delivery.id"
              :disabled="busyId === delivery.id"
              @click="askAgain(delivery)"
            />
            <Button
              :label="t('CRM_AI_DELIVERIES.DELETE')"
              icon="i-lucide-trash-2"
              variant="ghost"
              color="ruby"
              size="sm"
              type="button"
              data-testid="delivery-delete"
              @click="confirmRemove(delivery)"
            />
          </div>
        </li>
      </ul>
      <Button
        v-if="hasMore"
        class="self-center"
        :label="t('CRM_AI_DELIVERIES.MORE')"
        variant="faded"
        color="slate"
        size="sm"
        type="button"
        data-testid="deliveries-more"
        :is-loading="isLoadingMore"
        @click="loadMore"
      />
    </template>

    <Dialog
      ref="removeDialog"
      type="alert"
      :title="t('CRM_AI_DELIVERIES.DELETE_TITLE')"
      :description="
        t('CRM_AI_DELIVERIES.DELETE_HELP', { title: removing?.title || '' })
      "
      :confirm-button-label="t('CRM_AI_DELIVERIES.DELETE')"
      @confirm="remove"
    />
  </CrmPageLayout>
</template>
