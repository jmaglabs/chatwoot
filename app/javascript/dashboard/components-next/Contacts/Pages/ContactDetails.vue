<script setup>
import { computed, ref, onMounted } from 'vue';
import { useI18n } from 'vue-i18n';
import { useStore, useMapGetter } from 'dashboard/composables/store';
import { useAlert } from 'dashboard/composables';
import { usePolicy } from 'dashboard/composables/usePolicy';
import { useExactTimestamp } from 'shared/composables/useExactTimestamp';
import { useLocale } from 'shared/composables/useLocale';
import { relativeTime } from 'dashboard/components-next/listing/relativeTime';

import Avatar from 'dashboard/components-next/avatar/Avatar.vue';
import Button from 'dashboard/components-next/button/Button.vue';
import ContactLabels from 'dashboard/components-next/Contacts/ContactLabels/ContactLabels.vue';
import ContactsForm from 'dashboard/components-next/Contacts/ContactsForm/ContactsForm.vue';
import ConfirmContactDeleteDialog from 'dashboard/components-next/Contacts/ContactsForm/ConfirmContactDeleteDialog.vue';
import ExportPersonDataDialog from 'dashboard/components-next/Contacts/ContactsForm/ExportPersonDataDialog.vue';
import AnonymizeContactDialog from 'dashboard/components-next/Contacts/ContactsForm/AnonymizeContactDialog.vue';
import ContactMarks from 'dashboard/routes/dashboard/conversation/contact/ContactMarks.vue';
import LeadRecord from 'dashboard/components-next/Contacts/Leads/LeadRecord.vue';
import Policy from 'dashboard/components/policy.vue';
import ContactOtherNames from 'dashboard/components-next/Contacts/ContactNames/ContactOtherNames.vue';
import InternalNameLock from 'dashboard/components-next/Contacts/ContactNames/InternalNameLock.vue';
import { contactDisplayName } from 'dashboard/helper/contactNames';

const props = defineProps({
  selectedContact: {
    type: Object,
    required: true,
  },
});

const emit = defineEmits(['goToContactsList']);

const exactTimestamp = useExactTimestamp();

const { t } = useI18n();
const { can } = usePolicy();
const canEdit = computed(() => can('contact_edit'));
const store = useStore();

const confirmDeleteContactDialogRef = ref(null);
const exportPersonDataDialogRef = ref(null);
const anonymizeContactDialogRef = ref(null);

const avatarFile = ref(null);
const avatarUrl = ref('');

const contactsFormRef = ref(null);

const uiFlags = useMapGetter('contacts/getUIFlags');
const isUpdating = computed(() => uiFlags.value.isUpdating);

const isFormInvalid = computed(() => contactsFormRef.value?.isFormInvalid);

const contactData = ref({});

const getInitialContactData = () => {
  if (!props.selectedContact) return {};
  return { ...props.selectedContact };
};

onMounted(() => {
  Object.assign(contactData.value, getInitialContactData());
});

const { resolvedLocale } = useLocale();

// "há 22 horas" / "22 hours ago", in the language of the person.
const timeAgo = time =>
  time
    ? relativeTime(time, resolvedLocale.value, Date.now(), { style: 'long' })
    : '';

const createdAt = computed(() => timeAgo(contactData.value?.createdAt));

// Shown only when the contact had some activity.
const lastActivityAt = computed(() =>
  timeAgo(contactData.value?.lastActivityAt)
);

// Set by the LGPD anonymization: the action cannot run twice.
const anonymizedAt = computed(() => {
  const value =
    props.selectedContact?.additionalAttributes?.lgpdAnonymizedAt || '';
  const date = value ? new Date(value) : null;
  if (!date || Number.isNaN(date.getTime())) return '';
  return new Intl.DateTimeFormat(resolvedLocale.value, {
    dateStyle: 'short',
  }).format(date);
});

// Internal name, else the name, else the WhatsApp name, else the phone.
const displayName = computed(() => contactDisplayName(props.selectedContact));

const avatarSrc = computed(() => {
  return avatarUrl.value ? avatarUrl.value : contactData.value?.thumbnail;
});

const handleFormUpdate = updatedData => {
  Object.assign(contactData.value, updatedData);
};

const updateContact = async () => {
  try {
    const { customAttributes, ...basicContactData } = contactData.value;
    await store.dispatch('contacts/update', {
      ...basicContactData,
      resolveLegacyCompany: true,
    });
    Object.assign(
      contactData.value,
      store.getters['contacts/getContactById'](props.selectedContact.id)
    );
    await store.dispatch(
      'contacts/fetchContactableInbox',
      props.selectedContact.id
    );
    useAlert(t('CONTACTS_LAYOUT.CARD.EDIT_DETAILS_FORM.SUCCESS_MESSAGE'));
  } catch (error) {
    useAlert(t('CONTACTS_LAYOUT.CARD.EDIT_DETAILS_FORM.ERROR_MESSAGE'));
  }
};

const openConfirmDeleteContactDialog = () => {
  confirmDeleteContactDialogRef.value?.dialogRef.open();
};

const handleAvatarUpload = async ({ file, url }) => {
  avatarFile.value = file;
  avatarUrl.value = url;

  try {
    await store.dispatch('contacts/update', {
      ...contactsFormRef.value?.state,
      avatar: file,
      isFormData: true,
    });
    useAlert(t('CONTACTS_LAYOUT.DETAILS.AVATAR.UPLOAD.SUCCESS_MESSAGE'));
  } catch {
    useAlert(t('CONTACTS_LAYOUT.DETAILS.AVATAR.UPLOAD.ERROR_MESSAGE'));
  }
};

const handleAvatarDelete = async () => {
  try {
    if (props.selectedContact && props.selectedContact.id) {
      await store.dispatch('contacts/deleteAvatar', props.selectedContact.id);
      useAlert(t('CONTACTS_LAYOUT.DETAILS.AVATAR.DELETE.SUCCESS_MESSAGE'));
    }
    avatarFile.value = null;
    avatarUrl.value = '';
    contactData.value.thumbnail = null;
  } catch (error) {
    useAlert(
      error.message
        ? error.message
        : t('CONTACTS_LAYOUT.DETAILS.AVATAR.DELETE.ERROR_MESSAGE')
    );
  }
};
</script>

<template>
  <div class="flex flex-col items-start gap-8 pb-6">
    <div class="flex flex-col items-start gap-3">
      <Avatar
        :src="avatarSrc || ''"
        :name="selectedContact?.name || displayName"
        :size="72"
        :allow-upload="canEdit"
        @upload="handleAvatarUpload"
        @delete="handleAvatarDelete"
      />
      <div class="flex flex-col gap-1">
        <h3 class="text-base font-medium text-n-slate-12 break-words">
          <InternalNameLock :contact="selectedContact" class="me-1" />
          {{ displayName }}
        </h3>
        <ContactOtherNames :contact="selectedContact" />
        <div class="flex flex-col gap-1.5">
          <span
            v-if="selectedContact?.identifier"
            class="inline-flex items-center gap-1 text-sm text-n-slate-11"
          >
            <span class="i-ph-user-gear text-n-slate-10 size-4" />
            {{ selectedContact?.identifier }}
          </span>
          <span
            class="inline-flex flex-wrap items-center gap-1 text-sm text-n-slate-11"
            data-testid="contact-dates"
          >
            <span
              v-if="selectedContact?.identifier"
              class="i-ph-activity text-n-slate-10 size-4"
            />
            <span
              v-if="createdAt"
              v-tooltip.top="{
                content: exactTimestamp(contactData?.createdAt),
                delay: { show: 500, hide: 0 },
              }"
            >
              {{
                $t('CONTACTS_LAYOUT.DETAILS.CREATED_AT', { date: createdAt })
              }}
            </span>
            <template v-if="lastActivityAt">
              <span v-if="createdAt" aria-hidden="true">•</span>
              <span
                v-tooltip.top="{
                  content: exactTimestamp(contactData?.lastActivityAt),
                  delay: { show: 500, hide: 0 },
                }"
              >
                {{
                  $t('CONTACTS_LAYOUT.DETAILS.LAST_ACTIVITY', {
                    date: lastActivityAt,
                  })
                }}
              </span>
            </template>
          </span>
        </div>
      </div>
      <div class="flex flex-col gap-2" data-testid="contact-labels-block">
        <span class="text-sm font-medium text-n-slate-12">
          {{ t('CONTACTS_LAYOUT.DETAILS.LABELS_TITLE') }}
        </span>
        <ContactLabels :contact-id="selectedContact?.id" />
      </div>
      <ContactMarks
        v-if="selectedContact?.id"
        :contact-id="selectedContact.id"
        class="max-w-md"
      />
      <LeadRecord v-if="selectedContact?.id" :contact-id="selectedContact.id" />
    </div>
    <div class="flex flex-col items-start gap-6">
      <ContactsForm
        ref="contactsFormRef"
        :contact-data="contactData"
        is-details-view
        :inert="!canEdit || null"
        @update="handleFormUpdate"
      />
      <Button
        v-if="canEdit"
        :label="t('CONTACTS_LAYOUT.CARD.EDIT_DETAILS_FORM.UPDATE_BUTTON')"
        size="sm"
        :is-loading="isUpdating"
        :disabled="isUpdating || isFormInvalid"
        @click="updateContact"
      />
    </div>
    <Policy :permissions="['administrator']">
      <div
        class="mb-8 flex w-full flex-col items-start gap-4 border-t border-n-strong pt-6"
      >
        <div class="flex flex-col gap-2">
          <h6 class="text-base font-medium text-n-slate-12">
            {{ t('CONTACTS_LAYOUT.DETAILS.PERSON_DATA.TITLE') }}
          </h6>
          <span class="text-sm text-n-slate-11">
            {{ t('CONTACTS_LAYOUT.DETAILS.PERSON_DATA.DESCRIPTION') }}
          </span>
        </div>
        <Button
          :label="t('CONTACTS_LAYOUT.DETAILS.PERSON_DATA.EXPORT')"
          icon="i-lucide-download"
          slate
          outline
          @click="exportPersonDataDialogRef?.open()"
        />
      </div>
      <div
        class="mb-8 flex w-full flex-col items-start gap-4 border-t border-n-strong pt-6"
        data-testid="contact-anonymize-section"
      >
        <div class="flex flex-col gap-2">
          <h6 class="text-base font-medium text-n-slate-12">
            {{ t('LGPD.ANONYMIZE.TITLE') }}
          </h6>
          <span
            v-if="anonymizedAt"
            class="text-sm text-n-slate-11"
            data-testid="contact-anonymized-at"
          >
            {{ t('LGPD.ANONYMIZE.ANONYMIZED_ON', { date: anonymizedAt }) }}
          </span>
          <span v-else class="text-sm text-n-slate-11">
            {{ t('LGPD.ANONYMIZE.DESCRIPTION') }}
          </span>
        </div>
        <Button
          v-if="!anonymizedAt"
          :label="t('LGPD.ANONYMIZE.BUTTON')"
          icon="i-lucide-user-x"
          ruby
          outline
          @click="anonymizeContactDialogRef?.open()"
        />
      </div>
      <ExportPersonDataDialog
        v-if="selectedContact?.id"
        ref="exportPersonDataDialogRef"
        :contact-id="selectedContact.id"
      />
      <AnonymizeContactDialog
        v-if="selectedContact?.id && !anonymizedAt"
        ref="anonymizeContactDialogRef"
        :contact-id="selectedContact.id"
      />
    </Policy>
    <template v-if="can('contact_delete')">
      <div
        class="flex flex-col items-start w-full gap-4 pt-6 border-t border-n-strong"
      >
        <div class="flex flex-col gap-2">
          <h6 class="text-base font-medium text-n-slate-12">
            {{ t('CONTACTS_LAYOUT.DETAILS.DELETE_CONTACT') }}
          </h6>
          <span class="text-sm text-n-slate-11">
            {{ t('CONTACTS_LAYOUT.DETAILS.DELETE_CONTACT_DESCRIPTION') }}
          </span>
        </div>
        <Button
          :label="t('CONTACTS_LAYOUT.DETAILS.DELETE_CONTACT')"
          color="ruby"
          @click="openConfirmDeleteContactDialog"
        />
      </div>
      <ConfirmContactDeleteDialog
        ref="confirmDeleteContactDialogRef"
        :selected-contact="selectedContact"
        @go-to-contacts-list="emit('goToContactsList')"
      />
    </template>
  </div>
</template>
