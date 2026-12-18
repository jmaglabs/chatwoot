<script setup>
import { ref } from 'vue';
import { useRouter } from 'vue-router';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { useAccount } from 'dashboard/composables/useAccount';
import DataExportsAPI from 'dashboard/api/dataExports';
import { exportErrorMessage } from 'dashboard/routes/dashboard/settings/data/exportError';

import Dialog from 'dashboard/components-next/dialog/Dialog.vue';

// "Dados da pessoa (LGPD)": queues a ZIP with everything the account keeps
// about this contact and opens the export page, where the file is downloaded.
const props = defineProps({
  contactId: { type: [Number, String], required: true },
});

const { t } = useI18n();
const router = useRouter();
const { accountScopedRoute } = useAccount();

const dialogRef = ref(null);
const includeInternal = ref(true);
const isCreating = ref(false);
const error = ref('');

const open = () => {
  includeInternal.value = true;
  error.value = '';
  dialogRef.value?.open();
};

const browserTimeZone = () =>
  Intl.DateTimeFormat().resolvedOptions().timeZone || 'UTC';

const createExport = async () => {
  if (isCreating.value) return;
  isCreating.value = true;
  error.value = '';
  try {
    const { data } = await DataExportsAPI.create({
      data_type: 'person',
      contact_id: props.contactId,
      include_internal: includeInternal.value,
      time_zone: browserTimeZone(),
    });
    dialogRef.value?.close();
    useAlert(t('CONTACTS_LAYOUT.DETAILS.PERSON_DATA.QUEUED'));
    router.push(
      accountScopedRoute('settings_data_export_show', { dataExportId: data.id })
    );
  } catch (failure) {
    error.value = exportErrorMessage(failure, t);
  } finally {
    isCreating.value = false;
  }
};

defineExpose({ open });
</script>

<template>
  <Dialog
    ref="dialogRef"
    :title="t('CONTACTS_LAYOUT.DETAILS.PERSON_DATA.DIALOG_TITLE')"
    :description="t('CONTACTS_LAYOUT.DETAILS.PERSON_DATA.DIALOG_DESCRIPTION')"
    :confirm-button-label="t('CONTACTS_LAYOUT.DETAILS.PERSON_DATA.CONFIRM')"
    :is-loading="isCreating"
    :disable-confirm-button="isCreating"
    overflow-y-auto
    @confirm="createExport"
  >
    <div class="flex flex-col gap-4">
      <label class="flex items-start gap-2 text-sm text-n-slate-12">
        <input v-model="includeInternal" type="checkbox" class="mt-1" />
        <span class="flex min-w-0 flex-col gap-0.5">
          {{ t('CONTACTS_LAYOUT.DETAILS.PERSON_DATA.INCLUDE_INTERNAL') }}
          <span class="text-xs text-n-slate-11">
            {{ t('CONTACTS_LAYOUT.DETAILS.PERSON_DATA.INCLUDE_INTERNAL_HINT') }}
          </span>
        </span>
      </label>
      <ul
        class="m-0 flex list-disc flex-col gap-1 ps-4 text-xs text-n-slate-11"
      >
        <li>{{ t('CONTACTS_LAYOUT.DETAILS.PERSON_DATA.NOTICE_EXPIRY') }}</li>
        <li>{{ t('CONTACTS_LAYOUT.DETAILS.PERSON_DATA.NOTICE_NOT_SENT') }}</li>
        <li>{{ t('CONTACTS_LAYOUT.DETAILS.PERSON_DATA.NOTICE_AUDIT') }}</li>
      </ul>
      <p v-if="error" role="alert" class="m-0 text-sm text-n-ruby-11">
        {{ error }}
      </p>
    </div>
  </Dialog>
</template>
