<script setup>
import { ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import CrmWonCardLeadsAPI from 'dashboard/api/crmWonCardLeads';
import Policy from 'dashboard/components/policy.vue';
import Button from 'dashboard/components-next/button/Button.vue';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';

// Leads who won a card before the "customer" situation existed. Nobody changes
// before the administrator sees how many there are and confirms.
const { t } = useI18n();

const count = ref(0);
const isCounting = ref(false);
const isConverting = ref(false);
const dialogRef = ref(null);

const preview = async () => {
  isCounting.value = true;
  try {
    const { data } = await CrmWonCardLeadsAPI.count();
    count.value = data.count;
    if (count.value) dialogRef.value.open();
    else useAlert(t('CRM_LEADS.WON_CARDS.NONE'));
  } catch (_) {
    useAlert(t('CRM_LEADS.WON_CARDS.ERROR'));
  } finally {
    isCounting.value = false;
  }
};

const convert = async () => {
  isConverting.value = true;
  try {
    await CrmWonCardLeadsAPI.convert();
    dialogRef.value.close();
    useAlert(t('CRM_LEADS.WON_CARDS.STARTED'));
  } catch (_) {
    useAlert(t('CRM_LEADS.WON_CARDS.ERROR'));
  } finally {
    isConverting.value = false;
  }
};
</script>

<template>
  <Policy :permissions="['administrator']">
    <Button
      :label="t('CRM_LEADS.WON_CARDS.PREVIEW')"
      icon="i-lucide-trophy"
      size="sm"
      color="slate"
      variant="faded"
      type="button"
      :is-loading="isCounting"
      :disabled="isCounting"
      data-testid="won-card-leads"
      @click="preview"
    />
    <Dialog
      ref="dialogRef"
      :title="t('CRM_LEADS.WON_CARDS.TITLE', { count }, count)"
      :description="t('CRM_LEADS.WON_CARDS.DESCRIPTION')"
      :confirm-button-label="t('CRM_LEADS.WON_CARDS.CONFIRM')"
      :is-loading="isConverting"
      @confirm="convert"
    />
  </Policy>
</template>
