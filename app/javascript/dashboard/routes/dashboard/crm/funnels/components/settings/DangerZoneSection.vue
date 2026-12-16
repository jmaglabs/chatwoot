<script setup>
import { ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRouter } from 'vue-router';
import { useAlert } from 'dashboard/composables';
import { useAccount } from 'dashboard/composables/useAccount';
import CrmFunnelsAPI from 'dashboard/api/crmFunnels';
import Button from 'dashboard/components-next/button/Button.vue';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import { apiErrorMessage } from '../../composables/useFunnelBoard';
import { ROUTES } from '../../helpers/constants';
import { forgetLastFunnelId } from '../../helpers/funnels';

// Last block of the settings page: deleting the funnel, with confirmation.
const props = defineProps({
  funnel: { type: Object, required: true },
});

const { t } = useI18n();
const router = useRouter();
const { accountId, accountScopedRoute } = useAccount();

const isDeleting = ref(false);
const deleteDialog = ref(null);

const confirmDelete = async () => {
  isDeleting.value = true;
  try {
    await CrmFunnelsAPI.delete(props.funnel.id);
    forgetLastFunnelId(accountId.value, props.funnel.id);
    deleteDialog.value?.close();
    useAlert(t('CRM_FUNNELS.SETTINGS.DELETE.DELETED'));
    router.push(accountScopedRoute(ROUTES.MANAGE));
  } catch (error) {
    useAlert(apiErrorMessage(error, t('CRM_FUNNELS.GENERIC_ERROR')));
  } finally {
    isDeleting.value = false;
  }
};
</script>

<template>
  <div
    class="flex flex-wrap items-center justify-between gap-3 p-4 border rounded-xl border-n-ruby-6 bg-n-ruby-2"
  >
    <div class="flex flex-col gap-1 min-w-0">
      <h3 class="text-sm font-medium text-n-slate-12 mb-0">
        {{ t('CRM_FUNNELS.SETTINGS.DELETE.TITLE') }}
      </h3>
      <p class="text-sm text-n-slate-11 mb-0">
        {{ t('CRM_FUNNELS.SETTINGS.DELETE.DESCRIPTION') }}
      </p>
    </div>
    <Button
      :label="t('CRM_FUNNELS.SETTINGS.DELETE.BUTTON')"
      icon="i-lucide-trash-2"
      size="sm"
      color="ruby"
      variant="faded"
      type="button"
      @click="deleteDialog?.open()"
    />
    <Dialog
      ref="deleteDialog"
      type="alert"
      :title="
        t('CRM_FUNNELS.SETTINGS.DELETE.CONFIRM_TITLE', { name: funnel.name })
      "
      :description="t('CRM_FUNNELS.SETTINGS.DELETE.CONFIRM_DESCRIPTION')"
      :confirm-button-label="t('CRM_FUNNELS.SETTINGS.DELETE.CONFIRM')"
      :cancel-button-label="t('CRM_FUNNELS.CANCEL')"
      :is-loading="isDeleting"
      @confirm="confirmDelete"
    />
  </div>
</template>
