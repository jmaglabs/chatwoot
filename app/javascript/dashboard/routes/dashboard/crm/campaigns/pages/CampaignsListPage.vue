<script setup>
import { onMounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRouter } from 'vue-router';
import { useAlert } from 'dashboard/composables';
import { useAccount } from 'dashboard/composables/useAccount';
import CrmCampaignsAPI from 'dashboard/api/crmCampaigns';
import Button from 'dashboard/components-next/button/Button.vue';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import CrmPageLayout from '../../components/CrmPageLayout.vue';
import { formatDateTime } from '../../funnels/helpers/time';
import { apiErrorMessage } from '../../funnels/composables/useFunnelBoard';
import { KIND_ICONS, ROUTES, campaignStatusClass } from '../helpers/constants';

// Funnel campaigns of the account (administrators): kind, status, audience
// funnel and how far the sending went. Red is a failure, amber is waiting.
const { t, locale } = useI18n();
const router = useRouter();
const { accountScopedRoute } = useAccount();

const campaigns = ref([]);
const isLoading = ref(true);
const hasError = ref(false);
const pendingCampaign = ref(null);
const deleteDialog = ref(null);
const isDeleting = ref(false);

const load = async () => {
  isLoading.value = true;
  hasError.value = false;
  try {
    const { data } = await CrmCampaignsAPI.get();
    campaigns.value = data.payload || [];
  } catch (error) {
    hasError.value = true;
  } finally {
    isLoading.value = false;
  }
};

const count = (campaign, ...statuses) =>
  statuses.reduce((sum, status) => sum + (campaign.counts?.[status] || 0), 0);

const doneCount = campaign => count(campaign, 'sent', 'enrolled');
const waitingCount = campaign => count(campaign, 'pending', 'queued');
const failedCount = campaign => count(campaign, 'failed');

const askDelete = campaign => {
  pendingCampaign.value = campaign;
  deleteDialog.value?.open();
};

const confirmDelete = async () => {
  const campaign = pendingCampaign.value;
  if (!campaign) return;
  isDeleting.value = true;
  try {
    await CrmCampaignsAPI.delete(campaign.id);
    campaigns.value = campaigns.value.filter(item => item.id !== campaign.id);
    deleteDialog.value?.close();
    useAlert(t('CRM_CAMPAIGNS.DETAIL.DELETED_ALERT'));
  } catch (error) {
    useAlert(apiErrorMessage(error, t('CRM_CAMPAIGNS.GENERIC_ERROR')));
  } finally {
    isDeleting.value = false;
  }
};

onMounted(load);
</script>

<template>
  <CrmPageLayout
    :title="t('CRM_CAMPAIGNS.TITLE')"
    :description="t('CRM_CAMPAIGNS.DESCRIPTION')"
  >
    <template #actions>
      <Button
        :label="t('CRM_CAMPAIGNS.LIST.CREATE')"
        icon="i-lucide-plus"
        size="sm"
        type="button"
        data-test="create-campaign"
        @click="router.push(accountScopedRoute(ROUTES.NEW))"
      />
    </template>

    <div v-if="isLoading" class="flex justify-center py-10">
      <Spinner />
    </div>
    <div
      v-else-if="hasError"
      class="flex flex-col items-center gap-3 py-10 text-center"
    >
      <p role="alert" class="mb-0 text-sm text-n-ruby-11">
        {{ t('CRM_CAMPAIGNS.LIST.LOAD_ERROR') }}
      </p>
      <Button
        :label="t('CRM_CAMPAIGNS.RETRY')"
        size="sm"
        color="slate"
        variant="faded"
        type="button"
        @click="load"
      />
    </div>
    <p
      v-else-if="!campaigns.length"
      class="py-10 mb-0 text-sm text-center text-n-slate-11"
      data-test="empty"
    >
      {{ t('CRM_CAMPAIGNS.LIST.EMPTY') }}
    </p>
    <ul
      v-else
      class="flex flex-col m-0 list-none border divide-y rounded-xl border-n-weak divide-n-weak"
    >
      <li
        v-for="campaign in campaigns"
        :key="campaign.id"
        class="flex items-start gap-3 px-4 py-3"
        data-test="campaign-row"
      >
        <RouterLink
          :to="accountScopedRoute(ROUTES.DETAIL, { campaignId: campaign.id })"
          class="flex flex-col flex-1 min-w-0 gap-1 rounded-md group"
        >
          <span class="flex flex-wrap items-center gap-2 min-w-0">
            <span
              class="min-w-0 text-sm font-medium break-words text-n-slate-12 group-hover:underline"
            >
              {{ campaign.name }}
            </span>
            <span
              class="px-1.5 py-0.5 text-xs rounded-md"
              :class="campaignStatusClass(campaign.status)"
              data-test="campaign-status"
            >
              {{ t(`CRM_CAMPAIGNS.STATUSES.${campaign.status}`) }}
            </span>
          </span>
          <span
            class="flex flex-wrap items-center min-w-0 text-xs gap-x-3 gap-y-1 text-n-slate-11"
          >
            <span class="inline-flex items-center gap-1">
              <Icon
                :icon="KIND_ICONS[campaign.kind] || 'i-lucide-send'"
                class="flex-shrink-0 size-3.5"
              />
              {{ t(`CRM_CAMPAIGNS.KINDS.${campaign.kind}`) }}
            </span>
            <span v-if="campaign.funnel_name" class="min-w-0 break-words">
              {{
                t('CRM_CAMPAIGNS.LIST.FUNNEL', { name: campaign.funnel_name })
              }}
            </span>
            <template v-if="campaign.status !== 'draft'">
              <span>
                {{
                  t('CRM_CAMPAIGNS.LIST.RECIPIENTS', {
                    count: campaign.recipients_count,
                  })
                }}
              </span>
              <span>
                {{
                  t('CRM_CAMPAIGNS.LIST.DONE', { count: doneCount(campaign) })
                }}
              </span>
              <span
                v-if="waitingCount(campaign)"
                class="text-n-amber-11"
                data-test="campaign-waiting"
              >
                {{
                  t('CRM_CAMPAIGNS.LIST.WAITING', {
                    count: waitingCount(campaign),
                  })
                }}
              </span>
              <span
                v-if="failedCount(campaign)"
                class="text-n-ruby-11"
                data-test="campaign-failed"
              >
                {{
                  t('CRM_CAMPAIGNS.LIST.FAILED', {
                    count: failedCount(campaign),
                  })
                }}
              </span>
            </template>
            <span>
              {{
                t('CRM_CAMPAIGNS.LIST.CREATED_AT', {
                  time: formatDateTime(locale, campaign.created_at),
                })
              }}
            </span>
          </span>
        </RouterLink>
        <Button
          v-if="campaign.deletable"
          icon="i-lucide-trash-2"
          size="sm"
          color="slate"
          variant="ghost"
          type="button"
          class="flex-shrink-0"
          :aria-label="t('CRM_CAMPAIGNS.LIST.DELETE')"
          :title="t('CRM_CAMPAIGNS.LIST.DELETE')"
          data-test="campaign-delete"
          @click="askDelete(campaign)"
        />
      </li>
    </ul>

    <Dialog
      ref="deleteDialog"
      type="alert"
      :title="t('CRM_CAMPAIGNS.DELETE.TITLE')"
      :description="
        t('CRM_CAMPAIGNS.DELETE.DESCRIPTION', {
          name: pendingCampaign?.name || '',
        })
      "
      :confirm-button-label="t('CRM_CAMPAIGNS.DELETE.CONFIRM')"
      :cancel-button-label="t('CRM_CAMPAIGNS.CANCEL')"
      :is-loading="isDeleting"
      @confirm="confirmDelete"
    />
  </CrmPageLayout>
</template>
