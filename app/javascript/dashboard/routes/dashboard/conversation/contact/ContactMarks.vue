<script setup>
import { useAccount } from 'dashboard/composables/useAccount';
import { useUISettings } from 'dashboard/composables/useUISettings';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';
import AccordionItem from 'dashboard/components/Accordion/AccordionItem.vue';
import ContactAiBlockToggle from './ContactAiBlockToggle.vue';
import ContactBlacklistToggle from './ContactBlacklistToggle.vue';
import ContactLeadToggle from './ContactLeadToggle.vue';
import ContactOptOutToggle from './ContactOptOutToggle.vue';
import ContactMarksSummary from './ContactMarksSummary.vue';

// The contact's on/off marks (lead, no automated messages, AI blocked, blacklist) on the contact
// page, as the same section used in the conversation panel: title, border,
// and the tags of the active marks while it is closed. Open or closed is
// remembered with the same setting as the panel.
defineProps({
  contactId: {
    type: [Number, String],
    required: true,
  },
});

const { isModuleOn } = useAccount();
const { isContactSidebarItemOpen, toggleSidebarUIState } = useUISettings();
const OPEN_KEY = 'is_contact_marks_open';
</script>

<template>
  <div class="w-full" data-testid="contact-marks">
    <AccordionItem
      :title="$t('CONTACT_PANEL.MARKS')"
      :is-open="isContactSidebarItemOpen(OPEN_KEY)"
      compact
      fixed
      @toggle="toggleSidebarUIState(OPEN_KEY)"
    >
      <template v-if="!isContactSidebarItemOpen(OPEN_KEY)" #button>
        <ContactMarksSummary
          :contact-id="contactId"
          :show-lead="isModuleOn(FEATURE_FLAGS.CRM_LEADS)"
        />
      </template>
      <div
        class="flex flex-col overflow-hidden divide-y rounded-b-lg divide-n-weak"
      >
        <ContactLeadToggle
          v-if="isModuleOn(FEATURE_FLAGS.CRM_LEADS)"
          :contact-id="contactId"
        />
        <ContactOptOutToggle :contact-id="contactId" />
        <ContactAiBlockToggle :contact-id="contactId" />
        <ContactBlacklistToggle :contact-id="contactId" />
      </div>
    </AccordionItem>
  </div>
</template>
