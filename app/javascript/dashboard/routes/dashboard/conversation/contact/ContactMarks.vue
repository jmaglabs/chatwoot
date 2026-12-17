<script setup>
import { useId } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAccount } from 'dashboard/composables/useAccount';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';
import ContactLeadToggle from './ContactLeadToggle.vue';
import ContactOptOutToggle from './ContactOptOutToggle.vue';

// The contact's on/off marks (lead, no automated messages) in one block.
defineProps({
  contactId: {
    type: [Number, String],
    required: true,
  },
});

const { t } = useI18n();
const { isModuleOn } = useAccount();
const titleId = `contact-marks-title-${useId()}`;
</script>

<template>
  <section
    class="flex flex-col w-full overflow-hidden border rounded-lg border-n-weak"
    :aria-labelledby="titleId"
    data-testid="contact-marks"
  >
    <h4
      :id="titleId"
      class="px-3 pt-2 mb-0 text-xs font-medium text-n-slate-11"
    >
      {{ t('CONTACT_PANEL.MARKS') }}
    </h4>
    <ContactLeadToggle
      v-if="isModuleOn(FEATURE_FLAGS.CRM_LEADS)"
      :contact-id="contactId"
      class="border-b border-n-weak"
    />
    <ContactOptOutToggle :contact-id="contactId" />
  </section>
</template>
