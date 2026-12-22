<script setup>
import { computed, nextTick, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useStore, useMapGetter } from 'dashboard/composables/store';
import { useAlert } from 'dashboard/composables';
import {
  DuplicateContactException,
  ExceptionWithMessage,
} from 'shared/helpers/CustomErrors';

import Button from 'dashboard/components-next/button/Button.vue';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import ContactsForm from 'dashboard/components-next/Contacts/ContactsForm/ContactsForm.vue';

// Quick edit from the list: open(contact).
const FORM_TEXTS = 'CONTACTS_LAYOUT.CARD.EDIT_DETAILS_FORM';

const { t } = useI18n();
const store = useStore();
const uiFlags = useMapGetter('contacts/getUIFlags');

const dialogRef = ref(null);
const formRef = ref(null);
const contact = ref(null);

const isSaving = computed(() => uiFlags.value.isUpdating);

const open = async ({
  id,
  name,
  internalName,
  whatsappName,
  email,
  companyId,
  phoneNumber,
  additionalAttributes,
}) => {
  contact.value = {
    id,
    name,
    internalName,
    whatsappName,
    email,
    companyId,
    phoneNumber,
    additionalAttributes,
  };
  await nextTick();
  dialogRef.value.open();
};

const close = () => dialogRef.value.close();

const errorText = error => {
  if (error instanceof ExceptionWithMessage) return error.data;
  if (error instanceof DuplicateContactException) {
    if (error.data?.includes('email')) {
      return t(`${FORM_TEXTS}.FORM.EMAIL_ADDRESS.DUPLICATE`);
    }
    if (error.data?.includes('phone_number')) {
      return t(`${FORM_TEXTS}.FORM.PHONE_NUMBER.DUPLICATE`);
    }
  }
  return t(`${FORM_TEXTS}.FORM.ERROR_MESSAGE`);
};

const save = async () => {
  if (isSaving.value || formRef.value?.isFormInvalid) return;
  try {
    await store.dispatch('contacts/update', {
      ...contact.value,
      resolveLegacyCompany: true,
    });
    useAlert(t(`${FORM_TEXTS}.SUCCESS_MESSAGE`));
    close();
  } catch (error) {
    useAlert(errorText(error));
  }
};

defineExpose({ open });
</script>

<template>
  <Dialog
    ref="dialogRef"
    width="3xl"
    overflow-y-auto
    :title="t('LISTING.CONTACTS.EDIT_TITLE')"
    @confirm="save"
    @close="contact = null"
  >
    <ContactsForm
      v-if="contact"
      ref="formRef"
      :contact-data="contact"
      @update="Object.assign(contact, $event)"
    />
    <template #footer>
      <div class="flex items-center justify-between w-full gap-3">
        <Button
          :label="t('DIALOG.BUTTONS.CANCEL')"
          variant="faded"
          color="slate"
          type="button"
          class="w-full"
          @click="close"
        />
        <Button
          type="submit"
          class="w-full"
          :label="t(`${FORM_TEXTS}.UPDATE_BUTTON`)"
          :disabled="formRef?.isFormInvalid"
          :is-loading="isSaving"
        />
      </div>
    </template>
  </Dialog>
</template>
