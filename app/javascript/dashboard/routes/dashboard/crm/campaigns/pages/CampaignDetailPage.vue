<script setup>
import { computed, onBeforeUnmount, onMounted, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute, useRouter } from 'vue-router';
import { useAlert } from 'dashboard/composables';
import { useAccount } from 'dashboard/composables/useAccount';
import CrmCampaignsAPI from 'dashboard/api/crmCampaigns';
import Button from 'dashboard/components-next/button/Button.vue';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import CrmPageLayout from '../../components/CrmPageLayout.vue';
import { formatDateTime } from '../../funnels/helpers/time';
import { apiErrorMessage } from '../../funnels/composables/useFunnelBoard';
import {
  COUNTERS,
  ROUTES,
  campaignStatusClass,
  counterTextClass,
  recipientStatusClass,
} from '../helpers/constants';

// One funnel campaign: what it does, its audience, the counters and the
// latest recipients. Start asks for confirmation showing how many contacts
// it reaches; Cancel stops what is still waiting. While it is sending the
// page refreshes itself.
const REFRESH_MS = 10000;

const { t, te, locale } = useI18n();
const route = useRoute();
const router = useRouter();
const { accountScopedRoute } = useAccount();

const campaign = ref(null);
const isLoading = ref(true);
const loadError = ref(false);
const isBusy = ref(false);
const startDialog = ref(null);
const cancelDialog = ref(null);
const deleteDialog = ref(null);
const startPreview = ref(null);
const isCounting = ref(false);
let refreshTimer = null;
let isUnmounted = false;

const campaignId = computed(() => route.params.campaignId);

const stopRefresh = () => {
  if (refreshTimer) clearTimeout(refreshTimer);
  refreshTimer = null;
};

const load = async ({ quiet = false } = {}) => {
  if (!quiet) {
    isLoading.value = true;
    loadError.value = false;
  }
  try {
    const { data } = await CrmCampaignsAPI.show(campaignId.value);
    campaign.value = data;
  } catch (error) {
    if (!quiet) loadError.value = true;
  } finally {
    isLoading.value = false;
  }
};

const scheduleRefresh = () => {
  stopRefresh();
  if (isUnmounted || !campaign.value?.cancellable) return;
  refreshTimer = setTimeout(async () => {
    await load({ quiet: true });
    scheduleRefresh();
  }, REFRESH_MS);
};

watch(() => campaign.value?.cancellable, scheduleRefresh);

const counters = computed(() =>
  (COUNTERS[campaign.value?.kind] || COUNTERS.message).map(status => ({
    status,
    count: campaign.value?.counts?.[status] || 0,
  }))
);

const audience = computed(() => campaign.value?.audience_names || {});

const stageNames = computed(() =>
  (audience.value.stages || []).map(stage => stage.name).join(', ')
);

const inboxNames = computed(() =>
  (audience.value.inboxes || []).map(inbox => inbox.name).join(', ')
);

const timeline = computed(() => {
  const item = campaign.value;
  if (!item) return [];
  const lines = [];
  const time = value => formatDateTime(locale.value, value);
  lines.push(
    item.created_by
      ? t('CRM_CAMPAIGNS.DETAIL.CREATED', {
          time: time(item.created_at),
          name: item.created_by.name,
        })
      : t('CRM_CAMPAIGNS.DETAIL.CREATED_NO_USER', {
          time: time(item.created_at),
        })
  );
  if (item.started_at) {
    lines.push(
      item.started_by
        ? t('CRM_CAMPAIGNS.DETAIL.STARTED', {
            time: time(item.started_at),
            name: item.started_by.name,
          })
        : t('CRM_CAMPAIGNS.DETAIL.STARTED_NO_USER', {
            time: time(item.started_at),
          })
    );
  }
  if (item.finished_at) {
    lines.push(
      t('CRM_CAMPAIGNS.DETAIL.FINISHED', { time: time(item.finished_at) })
    );
  }
  return lines;
});

const errorText = code => {
  if (!code) return '';
  const key = `CRM_CAMPAIGNS.ERROR_CODES.${code}`;
  return te(key) ? t(key) : t('CRM_CAMPAIGNS.ERROR_CODES.OTHER', { code });
};

const conversationRoute = recipient =>
  accountScopedRoute('inbox_conversation', {
    conversation_id: recipient.conversation.display_id,
  });

const startDescription = computed(() => {
  if (isCounting.value || !startPreview.value) {
    return t('CRM_CAMPAIGNS.START.LOADING');
  }
  const key =
    campaign.value?.kind === 'flow'
      ? 'CRM_CAMPAIGNS.START.DESCRIPTION_FLOW'
      : 'CRM_CAMPAIGNS.START.DESCRIPTION_MESSAGE';
  return t(key, { count: startPreview.value.count });
});

const startBlocked = computed(() => {
  const preview = startPreview.value;
  return (
    isCounting.value ||
    !preview ||
    !preview.count ||
    preview.over_limit ||
    preview.account_paused
  );
});

const askStart = async () => {
  startPreview.value = null;
  isCounting.value = true;
  startDialog.value?.open();
  try {
    const { data } = await CrmCampaignsAPI.preview(campaign.value.audience);
    startPreview.value = data;
  } catch (error) {
    startDialog.value?.close();
    useAlert(apiErrorMessage(error, t('CRM_CAMPAIGNS.GENERIC_ERROR')));
  } finally {
    isCounting.value = false;
  }
};

const runAction = async (action, dialog, message) => {
  if (isBusy.value) return;
  isBusy.value = true;
  try {
    const { data } = await action();
    campaign.value = data;
    dialog.value?.close();
    useAlert(message);
  } catch (error) {
    dialog.value?.close();
    useAlert(apiErrorMessage(error, t('CRM_CAMPAIGNS.GENERIC_ERROR')));
  } finally {
    isBusy.value = false;
  }
};

const confirmStart = () => {
  if (startBlocked.value) return;
  runAction(
    () => CrmCampaignsAPI.start(campaign.value.id),
    startDialog,
    t('CRM_CAMPAIGNS.DETAIL.STARTED_ALERT')
  );
};

const confirmCancel = () =>
  runAction(
    () => CrmCampaignsAPI.cancel(campaign.value.id),
    cancelDialog,
    t('CRM_CAMPAIGNS.DETAIL.CANCELLED_ALERT')
  );

const confirmDelete = async () => {
  if (isBusy.value) return;
  isBusy.value = true;
  try {
    await CrmCampaignsAPI.delete(campaign.value.id);
    deleteDialog.value?.close();
    useAlert(t('CRM_CAMPAIGNS.DETAIL.DELETED_ALERT'));
    router.push(accountScopedRoute(ROUTES.INDEX));
  } catch (error) {
    deleteDialog.value?.close();
    useAlert(apiErrorMessage(error, t('CRM_CAMPAIGNS.GENERIC_ERROR')));
  } finally {
    isBusy.value = false;
  }
};

onMounted(load);
onBeforeUnmount(() => {
  isUnmounted = true;
  stopRefresh();
});
</script>

<template>
  <CrmPageLayout
    :title="campaign?.name || t('CRM_CAMPAIGNS.TITLE')"
    :back-url="accountScopedRoute(ROUTES.INDEX)"
    :back-label="t('CRM_CAMPAIGNS.BACK')"
  >
    <template v-if="campaign" #actions>
      <Button
        v-if="campaign.editable"
        :label="t('CRM_CAMPAIGNS.DETAIL.EDIT')"
        icon="i-lucide-pencil"
        size="sm"
        color="slate"
        variant="faded"
        type="button"
        data-test="edit"
        @click="
          router.push(
            accountScopedRoute(ROUTES.EDIT, { campaignId: campaign.id })
          )
        "
      />
      <Button
        v-if="campaign.status === 'draft'"
        :label="t('CRM_CAMPAIGNS.DETAIL.START')"
        icon="i-lucide-play"
        size="sm"
        type="button"
        :disabled="isBusy"
        data-test="start"
        @click="askStart"
      />
      <Button
        v-if="campaign.cancellable"
        :label="t('CRM_CAMPAIGNS.DETAIL.CANCEL_CAMPAIGN')"
        icon="i-lucide-octagon-x"
        size="sm"
        color="ruby"
        variant="faded"
        type="button"
        :disabled="isBusy"
        data-test="cancel"
        @click="cancelDialog?.open()"
      />
      <Button
        v-if="campaign.deletable"
        :label="t('CRM_CAMPAIGNS.DETAIL.DELETE')"
        icon="i-lucide-trash-2"
        size="sm"
        color="slate"
        variant="ghost"
        type="button"
        :disabled="isBusy"
        data-test="delete"
        @click="deleteDialog?.open()"
      />
    </template>

    <div v-if="isLoading" class="flex justify-center py-10">
      <Spinner />
    </div>
    <div
      v-else-if="loadError || !campaign"
      class="flex flex-col items-center gap-3 py-10 text-center"
    >
      <p role="alert" class="mb-0 text-sm text-n-ruby-11">
        {{ t('CRM_CAMPAIGNS.DETAIL.LOAD_ERROR') }}
      </p>
      <Button
        :label="t('CRM_CAMPAIGNS.RETRY')"
        size="sm"
        color="slate"
        variant="faded"
        type="button"
        @click="load()"
      />
    </div>
    <template v-else>
      <section
        class="flex flex-col min-w-0 gap-3 p-4 border rounded-xl border-n-weak"
        data-test="summary"
      >
        <div class="flex flex-wrap items-center gap-2">
          <span
            class="px-1.5 py-0.5 text-xs rounded-md"
            :class="campaignStatusClass(campaign.status)"
            data-test="status"
          >
            {{ t(`CRM_CAMPAIGNS.STATUSES.${campaign.status}`) }}
          </span>
          <span class="text-sm text-n-slate-11">
            {{ t(`CRM_CAMPAIGNS.KINDS.${campaign.kind}`) }}
          </span>
        </div>
        <dl class="grid min-w-0 grid-cols-1 gap-3 m-0 sm:grid-cols-2">
          <div
            v-if="campaign.kind === 'message'"
            class="flex flex-col min-w-0 gap-0.5 sm:col-span-2"
          >
            <dt class="text-xs font-medium text-n-slate-11">
              {{ t('CRM_CAMPAIGNS.DETAIL.MESSAGE') }}
            </dt>
            <dd
              class="m-0 text-sm whitespace-pre-wrap break-words text-n-slate-12"
              data-test="content"
            >
              {{ campaign.content }}
            </dd>
          </div>
          <div v-else class="flex flex-col min-w-0 gap-0.5 sm:col-span-2">
            <dt class="text-xs font-medium text-n-slate-11">
              {{ t('CRM_CAMPAIGNS.DETAIL.FLOW') }}
            </dt>
            <dd class="m-0 text-sm break-words text-n-slate-12">
              {{ campaign.followup_flow?.name || '—' }}
            </dd>
          </div>
          <div class="flex flex-col min-w-0 gap-0.5">
            <dt class="text-xs font-medium text-n-slate-11">
              {{ t('CRM_CAMPAIGNS.DETAIL.FUNNEL') }}
            </dt>
            <dd class="m-0 text-sm break-words text-n-slate-12">
              {{ audience.funnel?.name || '—' }}
            </dd>
          </div>
          <div class="flex flex-col min-w-0 gap-0.5">
            <dt class="text-xs font-medium text-n-slate-11">
              {{ t('CRM_CAMPAIGNS.DETAIL.STAGES') }}
            </dt>
            <dd class="m-0 text-sm break-words text-n-slate-12">
              {{ stageNames || t('CRM_CAMPAIGNS.DETAIL.OPEN_CARDS') }}
            </dd>
          </div>
          <div class="flex flex-col min-w-0 gap-0.5">
            <dt class="text-xs font-medium text-n-slate-11">
              {{ t('CRM_CAMPAIGNS.DETAIL.INBOXES') }}
            </dt>
            <dd class="m-0 text-sm break-words text-n-slate-12">
              {{ inboxNames || t('CRM_CAMPAIGNS.DETAIL.ALL_INBOXES') }}
            </dd>
          </div>
          <div class="flex flex-col min-w-0 gap-0.5">
            <dt class="text-xs font-medium text-n-slate-11">
              {{ t('CRM_CAMPAIGNS.DETAIL.LABEL') }}
            </dt>
            <dd class="m-0 text-sm break-words text-n-slate-12">
              {{ audience.label || t('CRM_CAMPAIGNS.DETAIL.NO_LABEL') }}
            </dd>
          </div>
        </dl>
        <ul class="flex flex-col gap-0.5 m-0 list-none">
          <li
            v-for="line in timeline"
            :key="line"
            class="text-xs break-words text-n-slate-11"
          >
            {{ line }}
          </li>
        </ul>
      </section>

      <section
        v-if="campaign.status !== 'draft'"
        class="flex flex-col min-w-0 gap-3"
      >
        <div class="flex flex-wrap items-center justify-between gap-2">
          <h2 class="m-0 text-base font-medium text-n-slate-12">
            {{ t('CRM_CAMPAIGNS.DETAIL.PROGRESS') }}
          </h2>
          <Button
            :label="t('CRM_CAMPAIGNS.DETAIL.REFRESH')"
            icon="i-lucide-refresh-cw"
            size="xs"
            color="slate"
            variant="ghost"
            type="button"
            data-test="refresh"
            @click="load({ quiet: true })"
          />
        </div>
        <ul
          class="grid grid-cols-2 gap-2 m-0 list-none sm:grid-cols-3 lg:grid-cols-6"
          data-test="counters"
        >
          <li
            v-for="counter in counters"
            :key="counter.status"
            class="flex flex-col min-w-0 gap-0.5 p-3 border rounded-lg border-n-weak"
            :data-status="counter.status"
          >
            <span
              class="text-lg font-semibold"
              :class="counterTextClass(counter.status, counter.count)"
            >
              {{ counter.count }}
            </span>
            <span class="text-xs break-words text-n-slate-11">
              {{ t(`CRM_CAMPAIGNS.RECIPIENT_STATUSES.${counter.status}`) }}
            </span>
          </li>
        </ul>
      </section>

      <section class="flex flex-col min-w-0 gap-3">
        <div class="flex flex-col gap-0.5">
          <h2 class="m-0 text-base font-medium text-n-slate-12">
            {{ t('CRM_CAMPAIGNS.DETAIL.RECIPIENTS') }}
          </h2>
          <p class="mb-0 text-xs text-n-slate-11">
            {{ t('CRM_CAMPAIGNS.DETAIL.RECIPIENTS_HINT') }}
          </p>
        </div>
        <p
          v-if="!campaign.recipients?.length"
          class="py-6 mb-0 text-sm text-center text-n-slate-11"
          data-test="no-recipients"
        >
          {{ t('CRM_CAMPAIGNS.DETAIL.NO_RECIPIENTS') }}
        </p>
        <ul
          v-else
          class="flex flex-col m-0 list-none border divide-y rounded-xl border-n-weak divide-n-weak"
          data-test="recipients"
        >
          <li
            v-for="recipient in campaign.recipients"
            :key="recipient.id"
            class="flex flex-col min-w-0 gap-1 px-4 py-3 sm:flex-row sm:items-start sm:gap-3"
            data-test="recipient-row"
          >
            <div class="flex flex-col flex-1 min-w-0 gap-0.5">
              <span class="text-sm font-medium break-words text-n-slate-12">
                {{
                  recipient.contact?.name ||
                  t('CRM_CAMPAIGNS.DETAIL.NO_CONTACT')
                }}
              </span>
              <span class="text-xs break-words text-n-slate-11">
                {{
                  [recipient.card?.title, recipient.inbox?.name]
                    .filter(Boolean)
                    .join(' · ')
                }}
              </span>
              <RouterLink
                v-if="recipient.conversation"
                :to="conversationRoute(recipient)"
                class="self-start text-xs text-n-blue-11 hover:underline"
              >
                {{
                  t('CRM_CAMPAIGNS.DETAIL.OPEN_CONVERSATION', {
                    id: recipient.conversation.display_id,
                  })
                }}
              </RouterLink>
            </div>
            <div class="flex flex-col min-w-0 gap-0.5 sm:items-end sm:max-w-xs">
              <span
                class="self-start px-1.5 py-0.5 text-xs rounded-md sm:self-end"
                :class="recipientStatusClass(recipient.status)"
                data-test="recipient-status"
              >
                {{ t(`CRM_CAMPAIGNS.RECIPIENT_STATUSES.${recipient.status}`) }}
              </span>
              <span
                v-if="recipient.error_code"
                class="text-xs break-words sm:text-right"
                :class="
                  recipient.status === 'failed'
                    ? 'text-n-ruby-11'
                    : 'text-n-slate-11'
                "
                data-test="recipient-error"
              >
                {{ errorText(recipient.error_code) }}
              </span>
              <span class="text-xs text-n-slate-11">
                {{ formatDateTime(locale, recipient.updated_at) }}
              </span>
            </div>
          </li>
        </ul>
      </section>
    </template>

    <Dialog
      ref="startDialog"
      :title="t('CRM_CAMPAIGNS.START.TITLE')"
      :description="startDescription"
      :confirm-button-label="t('CRM_CAMPAIGNS.START.CONFIRM')"
      :cancel-button-label="t('CRM_CAMPAIGNS.CANCEL')"
      :disable-confirm-button="startBlocked"
      :is-loading="isBusy"
      @confirm="confirmStart"
    >
      <div
        v-if="startPreview"
        class="flex flex-col gap-2 text-sm break-words"
        data-test="start-preview"
      >
        <p
          v-if="startPreview.over_limit"
          class="mb-0 text-n-ruby-11"
          data-test="start-over-limit"
        >
          {{
            t('CRM_CAMPAIGNS.PREVIEW.OVER_LIMIT', {
              max: startPreview.max_recipients,
            })
          }}
        </p>
        <p
          v-if="startPreview.account_paused"
          class="mb-0 text-n-amber-11"
          data-test="start-paused"
        >
          {{ t('CRM_CAMPAIGNS.PREVIEW.PAUSED') }}
        </p>
        <p v-if="!startPreview.count" class="mb-0 text-n-slate-11">
          {{ t('CRM_CAMPAIGNS.PREVIEW.EMPTY') }}
        </p>
        <p
          v-if="startPreview.opted_out_count"
          class="mb-0 text-n-amber-11"
          data-test="start-opted-out"
        >
          {{
            t('CRM_CAMPAIGNS.START.OPTED_OUT', {
              count: startPreview.opted_out_count,
            })
          }}
        </p>
      </div>
    </Dialog>
    <Dialog
      ref="cancelDialog"
      type="alert"
      :title="t('CRM_CAMPAIGNS.CANCEL_DIALOG.TITLE')"
      :description="t('CRM_CAMPAIGNS.CANCEL_DIALOG.DESCRIPTION')"
      :confirm-button-label="t('CRM_CAMPAIGNS.CANCEL_DIALOG.CONFIRM')"
      :cancel-button-label="t('CRM_CAMPAIGNS.CANCEL')"
      :is-loading="isBusy"
      @confirm="confirmCancel"
    />
    <Dialog
      ref="deleteDialog"
      type="alert"
      :title="t('CRM_CAMPAIGNS.DELETE.TITLE')"
      :description="
        t('CRM_CAMPAIGNS.DELETE.DESCRIPTION', { name: campaign?.name || '' })
      "
      :confirm-button-label="t('CRM_CAMPAIGNS.DELETE.CONFIRM')"
      :cancel-button-label="t('CRM_CAMPAIGNS.CANCEL')"
      :is-loading="isBusy"
      @confirm="confirmDelete"
    />
  </CrmPageLayout>
</template>
