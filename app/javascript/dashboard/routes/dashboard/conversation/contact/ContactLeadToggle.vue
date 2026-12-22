<script setup>
import { computed, onBeforeUnmount, onMounted, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { useLeadEditor } from 'dashboard/composables/useLeadEditor';
import { usePolicy } from 'dashboard/composables/usePolicy';
import { useLeadMark } from 'dashboard/composables/useLeadMark';
import ContactAPI from 'dashboard/api/contacts';
import LeadPicker from 'dashboard/components-next/Contacts/Leads/LeadPicker.vue';
import LostReasonDialog from 'dashboard/components-next/Contacts/Leads/LostReasonDialog.vue';
import Switch from 'dashboard/components-next/switch/Switch.vue';
import { LEAD_CHANGED_EVENT } from 'dashboard/components-next/Contacts/Leads/lead';
import { emitter } from 'shared/helpers/mitt';
import { formatDateTime } from '../../crm/funnels/helpers/time';

// "Lead" mark of the contact, with its origin and date. Anyone who can edit
// contacts can turn it on or off; the rules never mark again someone turned off by hand.
// A lead also shows its situation and temperature, to change right here.
const props = defineProps({
  contactId: {
    type: [Number, String],
    default: null,
  },
});

const { t, locale } = useI18n();
const { originText, lostReasonText, fieldText } = useLeadMark();
const { can } = usePolicy();
const {
  reasonDialogRef,
  isSaving: isSavingChange,
  changeLead,
} = useLeadEditor();

const mark = ref(null);
const loadFailed = ref(false);
const isSaving = ref(false);

const isLead = computed(() => !!mark.value?.lead);
const isLocked = computed(
  () =>
    isSaving.value ||
    isSavingChange.value ||
    !mark.value ||
    !can('contact_edit')
);

// Hidden behind an info button (tap or hover), so the panel stays short.
const showHelp = ref(false);

const helpText = computed(() =>
  mark.value && !mark.value.lead && !mark.value.unmarked_at
    ? t('CRM_LEADS.CONTACT.OFF_HELP')
    : ''
);

const details = computed(() => {
  const data = mark.value;
  if (!data) return '';
  if (data.lead) {
    return t('CRM_LEADS.CONTACT.ON', {
      origin: originText(data.origin, data.origin_name),
      date: formatDateTime(locale.value, data.marked_at),
    });
  }
  if (!data.unmarked_at) return '';
  const date = formatDateTime(locale.value, data.unmarked_at);
  return data.unmarked_by_name
    ? t('CRM_LEADS.CONTACT.UNMARKED_BY', { name: data.unmarked_by_name, date })
    : t('CRM_LEADS.CONTACT.UNMARKED', { date });
});

// When it became a customer or was lost, by whom and why.
const outcome = computed(() => {
  const data = mark.value;
  if (!data?.lead || !['customer', 'lost'].includes(data.status)) return '';
  const values = {
    date: formatDateTime(locale.value, data.status_changed_at),
    name: data.status_changed_by_name,
  };
  if (data.status === 'lost') {
    const reason = lostReasonText(data.lost_reason, data.lost_reason_text);
    return values.name
      ? t('CRM_LEADS.CONTACT.LOST_BY', { ...values, reason })
      : t('CRM_LEADS.CONTACT.LOST', { ...values, reason });
  }
  if (data.status_from_card) {
    return t('CRM_LEADS.CONTACT.CUSTOMER_FROM_CARD', values);
  }
  return values.name
    ? t('CRM_LEADS.CONTACT.CUSTOMER_BY', values)
    : t('CRM_LEADS.CONTACT.CUSTOMER', values);
});

const announce = contactId =>
  emitter.emit(LEAD_CHANGED_EVENT, { contactId, source: 'toggle' });

const load = async () => {
  showHelp.value = false;
  mark.value = null;
  loadFailed.value = false;
  if (!props.contactId) return;
  const requestedId = props.contactId;
  try {
    const { data } = await ContactAPI.getLead(requestedId);
    if (requestedId === props.contactId) mark.value = data;
  } catch (_) {
    if (requestedId === props.contactId) loadFailed.value = true;
  }
};

const toggle = async value => {
  if (isLocked.value || value === isLead.value) return;
  const requestedId = props.contactId;
  isSaving.value = true;
  try {
    const { data } = value
      ? await ContactAPI.markAsLead(requestedId)
      : await ContactAPI.unmarkAsLead(requestedId);
    if (requestedId === props.contactId) mark.value = data;
    announce(requestedId);
    useAlert(
      value ? t('CRM_LEADS.CONTACT.MARKED') : t('CRM_LEADS.CONTACT.REMOVED')
    );
  } catch (_) {
    useAlert(t('CRM_LEADS.CONTACT.ERROR'));
  } finally {
    isSaving.value = false;
  }
};

const update = async changes => {
  const requestedId = props.contactId;
  const data = await changeLead({ id: requestedId }, changes);
  if (data && requestedId === props.contactId) mark.value = data;
  if (data) announce(requestedId);
};

watch(() => props.contactId, load, { immediate: true });

// The lead record on the contact page saves its own fields; reload so both match.
const onLeadChanged = ({ contactId, source } = {}) => {
  if (source !== 'toggle' && String(contactId) === String(props.contactId)) {
    load();
  }
};
onMounted(() => emitter.on(LEAD_CHANGED_EVENT, onLeadChanged));
onBeforeUnmount(() => emitter.off(LEAD_CHANGED_EVENT, onLeadChanged));
</script>

<template>
  <div
    class="flex flex-col gap-0.5 w-full px-3 py-2"
    data-testid="contact-lead"
  >
    <div class="flex items-center justify-between gap-3">
      <span
        class="flex items-start min-w-0 gap-2 text-sm font-medium text-n-slate-12"
        :title="helpText || undefined"
      >
        <span class="i-lucide-user-star size-4 flex-shrink-0 mt-0.5" />
        <span class="min-w-0 break-words">
          {{ t('CRM_LEADS.CONTACT.LABEL') }}
          <button
            v-if="helpText"
            type="button"
            class="inline-flex items-center justify-center p-0 align-middle rounded-full size-5 text-n-slate-10 hover:text-n-slate-12"
            :aria-label="t('CONTACT_PANEL.MARK_HELP')"
            :aria-expanded="showHelp"
            data-testid="contact-lead-help-toggle"
            @click="showHelp = !showHelp"
          >
            <span class="i-lucide-info size-3.5 flex-shrink-0" />
          </button>
        </span>
      </span>
      <Switch
        class="flex-shrink-0"
        :model-value="isLead"
        :disabled="isLocked"
        :aria-label="t('CRM_LEADS.CONTACT.LABEL')"
        data-testid="contact-lead-switch"
        @update:model-value="toggle"
      />
    </div>
    <p
      v-if="showHelp && helpText"
      class="text-xs text-n-slate-11 mb-0"
      data-testid="contact-lead-help"
    >
      {{ helpText }}
    </p>
    <p
      v-if="loadFailed"
      class="text-xs text-n-ruby-11 mb-0"
      data-testid="contact-lead-error"
    >
      {{ t('CRM_LEADS.CONTACT.LOAD_ERROR') }}
    </p>
    <p
      v-else-if="details"
      class="text-xs mb-0 text-n-slate-11 break-words"
      data-testid="contact-lead-details"
    >
      {{ details }}
    </p>
    <dl v-if="isLead" class="flex flex-col m-0 mt-1">
      <div
        v-for="field in ['status', 'temperature']"
        :key="field"
        class="flex items-center justify-between gap-2"
      >
        <dt class="text-sm text-n-slate-11">{{ fieldText(field) }}</dt>
        <dd class="m-0 -me-1">
          <LeadPicker
            :field="field"
            :value="mark[field] || ''"
            :disabled="isLocked"
            @select="update({ [field]: $event })"
          />
        </dd>
      </div>
    </dl>
    <p
      v-if="outcome"
      class="text-xs mb-0 text-n-slate-11 break-words"
      data-testid="contact-lead-outcome"
    >
      {{ outcome }}
    </p>
    <LostReasonDialog ref="reasonDialogRef" />
  </div>
</template>
