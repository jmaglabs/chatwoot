<script setup>
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import ContactAPI from 'dashboard/api/contacts';
import CrmSendStopAPI from 'dashboard/api/crmSendStop';
import LeadBadge from 'dashboard/components-next/Contacts/Leads/LeadBadge.vue';
import { useContactBlacklist } from 'dashboard/composables/useContactBlacklist';
import { useContactAiBlock } from 'dashboard/composables/useContactAiBlock';

// Small tags on the closed "Marks" section header, so a lead, a contact
// that asked for no automated messages, one with the AI blocked or one in the
// blacklist stays visible with the section closed.
// Read only: the switches live inside the section.
const props = defineProps({
  contactId: {
    type: [Number, String],
    required: true,
  },
  showLead: {
    type: Boolean,
    default: true,
  },
});

const { t } = useI18n();

const lead = ref(null);
const isLead = computed(() => Boolean(lead.value?.lead));
// Open leads show how warm they are; the others, how it ended.
const isClosed = computed(() =>
  ['customer', 'lost'].includes(lead.value?.status)
);
const optedOut = ref(false);
const { isBlacklisted } = useContactBlacklist(() => props.contactId);
const { isAiBlocked } = useContactAiBlock(() => props.contactId);

const load = async () => {
  lead.value = null;
  optedOut.value = false;
  const requestedId = props.contactId;
  if (!requestedId) return;
  const [mark, optOut] = await Promise.allSettled([
    props.showLead ? ContactAPI.getLead(requestedId) : Promise.resolve(null),
    CrmSendStopAPI.getContactOptOut(requestedId),
  ]);
  if (requestedId !== props.contactId) return;
  lead.value = mark.value?.data || null;
  optedOut.value = !!(
    optOut.status === 'fulfilled' && optOut.value?.data?.opted_out
  );
};

watch(() => [props.contactId, props.showLead], load, { immediate: true });
</script>

<template>
  <span
    class="flex flex-wrap items-center justify-end min-w-0 gap-1"
    :class="{ 'mr-3': isLead || optedOut || isAiBlocked || isBlacklisted }"
    data-testid="contact-marks-summary"
  >
    <span
      v-if="isLead"
      class="px-1.5 py-0.5 text-xs font-medium leading-4 rounded-md bg-n-blue-3 text-n-blue-11"
      data-testid="contact-marks-badge"
    >
      {{ t('CONTACT_PANEL.MARKS_BADGE.LEAD') }}
    </span>
    <LeadBadge v-if="isLead && isClosed" field="status" :value="lead.status" />
    <LeadBadge
      v-else-if="lead?.temperature"
      field="temperature"
      :value="lead.temperature"
    />
    <span
      v-if="optedOut"
      class="px-1.5 py-0.5 text-xs font-medium leading-4 rounded-md bg-n-amber-3 text-n-amber-11"
      data-testid="contact-marks-badge"
    >
      {{ t('CONTACT_PANEL.MARKS_BADGE.NO_AUTOMATED') }}
    </span>
    <span
      v-if="isAiBlocked"
      class="px-1.5 py-0.5 text-xs font-medium leading-4 rounded-md bg-n-iris-3 text-n-iris-11"
      data-testid="contact-marks-badge"
    >
      {{ t('CONTACT_PANEL.MARKS_BADGE.AI_BLOCKED') }}
    </span>
    <span
      v-if="isBlacklisted"
      class="px-1.5 py-0.5 text-xs font-medium leading-4 rounded-md bg-n-ruby-3 text-n-ruby-11"
      data-testid="contact-marks-badge"
    >
      {{ t('CONTACT_PANEL.MARKS_BADGE.BLACKLIST') }}
    </span>
  </span>
</template>
