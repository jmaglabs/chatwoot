<script setup>
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import CrmSendStopAPI from 'dashboard/api/crmSendStop';
import Switch from 'dashboard/components-next/switch/Switch.vue';

// "Do not send automated messages" mark of the contact. Any agent can turn
// it on (to honor a customer's request); only administrators can turn it off.
const props = defineProps({
  contactId: {
    type: [Number, String],
    default: null,
  },
});

const { t, locale } = useI18n();

const optOut = ref(null);
const loadFailed = ref(false);
const isSaving = ref(false);

const optedOut = computed(() => !!optOut.value?.opted_out);
const canRemove = computed(() => !!optOut.value?.can_remove);
const isLocked = computed(
  () => isSaving.value || !optOut.value || (optedOut.value && !canRemove.value)
);

const formatDate = value => {
  if (!value) return '';
  const date = new Date(value);
  if (Number.isNaN(date.getTime())) return '';
  return new Intl.DateTimeFormat(
    String(locale.value || 'en').replace('_', '-'),
    { dateStyle: 'short' }
  ).format(date);
};

const details = computed(() => {
  const data = optOut.value;
  if (!data) return '';
  if (!data.opted_out) return '';
  const date = formatDate(data.created_at);
  if (data.reason === 'keyword' && data.keyword) {
    return t('CRM_SEND_STOP.CONTACT.ON_KEYWORD', {
      keyword: data.keyword,
      date,
    });
  }
  if (data.reason === 'api') return t('CRM_SEND_STOP.CONTACT.ON_API', { date });
  if (data.created_by?.name) {
    return t('CRM_SEND_STOP.CONTACT.ON_MANUAL_BY', {
      name: data.created_by.name,
      date,
    });
  }
  return t('CRM_SEND_STOP.CONTACT.ON_MANUAL', { date });
});

// Asked by the customer inside WhatsApp: it stops campaigns only.
const marketingDetails = computed(() =>
  optOut.value?.marketing_opted_out_at
    ? t('CRM_SEND_STOP.CONTACT.MARKETING_STOPPED', {
        date: formatDate(optOut.value.marketing_opted_out_at),
      })
    : ''
);

// Hidden behind an info button (tap or hover), so the panel stays short.
const showHelp = ref(false);

const helpText = computed(() =>
  optOut.value && !optOut.value.opted_out
    ? t('CRM_SEND_STOP.CONTACT.OFF_HELP')
    : ''
);

const load = async () => {
  showHelp.value = false;
  optOut.value = null;
  loadFailed.value = false;
  if (!props.contactId) return;
  const requestedId = props.contactId;
  try {
    const { data } = await CrmSendStopAPI.getContactOptOut(requestedId);
    if (requestedId === props.contactId) optOut.value = data;
  } catch (_) {
    if (requestedId === props.contactId) loadFailed.value = true;
  }
};

const toggle = async value => {
  if (isLocked.value || value === optedOut.value) return;
  isSaving.value = true;
  try {
    const request = value
      ? CrmSendStopAPI.markContactOptOut(props.contactId)
      : CrmSendStopAPI.removeContactOptOut(props.contactId);
    const { data } = await request;
    optOut.value = data;
    useAlert(
      value
        ? t('CRM_SEND_STOP.CONTACT.MARKED')
        : t('CRM_SEND_STOP.CONTACT.REMOVED')
    );
  } catch (_) {
    useAlert(t('CRM_SEND_STOP.CONTACT.ERROR'));
  } finally {
    isSaving.value = false;
  }
};

watch(() => props.contactId, load, { immediate: true });
</script>

<template>
  <div
    class="flex flex-col gap-0.5 w-full px-3 py-2"
    :class="{ 'bg-n-amber-3': optedOut }"
    data-testid="contact-opt-out"
  >
    <div class="flex items-center justify-between gap-3">
      <span
        class="flex items-start min-w-0 gap-2 text-sm font-medium"
        :class="optedOut ? 'text-n-amber-11' : 'text-n-slate-12'"
        :title="helpText || undefined"
      >
        <span class="i-lucide-message-square-off size-4 flex-shrink-0 mt-0.5" />
        <span class="min-w-0 break-words">
          {{ t('CRM_SEND_STOP.CONTACT.LABEL') }}
          <button
            v-if="helpText"
            type="button"
            class="inline-flex items-center justify-center p-0 align-middle rounded-full size-5 text-n-slate-10 hover:text-n-slate-12"
            :aria-label="t('CONTACT_PANEL.MARK_HELP')"
            :aria-expanded="showHelp"
            data-testid="contact-opt-out-help-toggle"
            @click="showHelp = !showHelp"
          >
            <span class="i-lucide-info size-3.5 flex-shrink-0" />
          </button>
        </span>
      </span>
      <Switch
        class="flex-shrink-0"
        :model-value="optedOut"
        :disabled="isLocked"
        :aria-label="t('CRM_SEND_STOP.CONTACT.LABEL')"
        data-testid="contact-opt-out-switch"
        @update:model-value="toggle"
      />
    </div>
    <p
      v-if="showHelp && helpText"
      class="text-xs text-n-slate-11 mb-0"
      data-testid="contact-opt-out-help"
    >
      {{ helpText }}
    </p>
    <p
      v-if="loadFailed"
      class="text-xs text-n-ruby-11 mb-0"
      data-testid="contact-opt-out-error"
    >
      {{ t('CRM_SEND_STOP.CONTACT.LOAD_ERROR') }}
    </p>
    <p
      v-else-if="details"
      class="text-xs mb-0"
      :class="optedOut ? 'text-n-amber-11' : 'text-n-slate-11'"
      data-testid="contact-opt-out-details"
    >
      {{ details }}
    </p>
    <p
      v-if="marketingDetails"
      class="text-xs text-n-amber-11 mb-0"
      data-testid="contact-marketing-opt-out"
    >
      {{ marketingDetails }}
    </p>
    <p
      v-if="optedOut && !canRemove"
      class="text-xs text-n-slate-11 mb-0"
      data-testid="contact-opt-out-admin-only"
    >
      {{ t('CRM_SEND_STOP.CONTACT.ADMIN_ONLY') }}
    </p>
  </div>
</template>
