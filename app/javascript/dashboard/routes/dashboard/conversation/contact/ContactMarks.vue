<script setup>
import { useI18n } from 'vue-i18n';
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
</script>

<template>
  <section
    class="flex flex-col w-full overflow-hidden border rounded-lg border-n-weak"
    aria-labelledby="contact-marks-title"
    data-testid="contact-marks"
  >
    <h4
      id="contact-marks-title"
      class="px-3 pt-2 mb-0 text-xs font-medium text-n-slate-11"
    >
      {{ t('CONTACT_PANEL.MARKS') }}
    </h4>
    <ContactLeadToggle :contact-id="contactId" />
    <ContactOptOutToggle
      :contact-id="contactId"
      class="border-t border-n-weak"
    />
  </section>
</template>
