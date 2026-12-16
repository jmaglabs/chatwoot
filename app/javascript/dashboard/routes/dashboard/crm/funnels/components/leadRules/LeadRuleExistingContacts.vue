<script setup>
import { ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import CrmLeadRulesAPI from 'dashboard/api/crmLeadRules';
import Button from 'dashboard/components-next/button/Button.vue';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import { apiErrorMessage } from '../../composables/useFunnelBoard';

// Applies the saved rule to the contacts that were already here. Nothing is
// marked before the administrator sees how many there are and confirms.
const props = defineProps({
  rule: { type: Object, required: true },
});

const { t } = useI18n();

const count = ref(null);
const isCounting = ref(false);
const isApplying = ref(false);
const confirmDialog = ref(null);

const preview = async () => {
  isCounting.value = true;
  try {
    const { data } = await CrmLeadRulesAPI.countExistingContacts(props.rule.id);
    count.value = data.count;
  } catch (error) {
    count.value = null;
    useAlert(t('CRM_LEADS.EXISTING.ERROR'));
  } finally {
    isCounting.value = false;
  }
};

const apply = async () => {
  isApplying.value = true;
  try {
    await CrmLeadRulesAPI.markExistingContacts(props.rule.id);
    confirmDialog.value?.close();
    count.value = null;
    useAlert(t('CRM_LEADS.EXISTING.STARTED'));
  } catch (error) {
    useAlert(apiErrorMessage(error, t('CRM_LEADS.RULES.GENERIC_ERROR')));
  } finally {
    isApplying.value = false;
  }
};

// The count belongs to the saved rule.
watch(
  () => props.rule,
  () => {
    count.value = null;
  }
);
</script>

<template>
  <section
    class="flex flex-col max-w-3xl gap-3 p-4 border rounded-xl border-n-weak"
    aria-labelledby="crm-lead-rule-existing-title"
  >
    <h2
      id="crm-lead-rule-existing-title"
      class="mb-0 text-sm font-medium text-n-slate-12"
    >
      {{ t('CRM_LEADS.EXISTING.TITLE') }}
    </h2>
    <p class="mb-0 text-sm text-n-slate-11">
      {{ t('CRM_LEADS.EXISTING.DESCRIPTION') }}
    </p>
    <p
      v-if="rule.condition_type === 'whatsapp_ad'"
      class="mb-0 text-sm text-n-slate-11"
    >
      {{ t('CRM_LEADS.EXISTING.AD_HINT') }}
    </p>
    <p
      v-if="count !== null"
      role="status"
      class="mb-0 text-sm font-medium text-n-slate-12"
      data-testid="lead-rule-count"
    >
      {{ t('CRM_LEADS.EXISTING.COUNT', { count }, count) }}
    </p>
    <div class="flex flex-wrap items-center gap-2">
      <Button
        :label="t('CRM_LEADS.EXISTING.PREVIEW')"
        size="sm"
        color="slate"
        variant="faded"
        :is-loading="isCounting"
        :disabled="isCounting || rule.incomplete"
        @click="preview"
      />
      <Button
        v-if="count"
        :label="t('CRM_LEADS.EXISTING.APPLY')"
        size="sm"
        @click="confirmDialog?.open()"
      />
    </div>
    <Dialog
      ref="confirmDialog"
      :title="
        t('CRM_LEADS.EXISTING.DIALOG_TITLE', { count: count || 0 }, count || 0)
      "
      :description="t('CRM_LEADS.EXISTING.DIALOG_DESCRIPTION')"
      :confirm-button-label="t('CRM_LEADS.EXISTING.APPLY')"
      :cancel-button-label="t('CRM_LEADS.RULE.CANCEL')"
      :is-loading="isApplying"
      @confirm="apply"
    />
  </section>
</template>
