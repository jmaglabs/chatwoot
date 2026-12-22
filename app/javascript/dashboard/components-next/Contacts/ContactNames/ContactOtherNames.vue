<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { contactNames } from 'dashboard/helper/contactNames';

// The names of a contact that are not the one shown in large text: the
// person's name, when an internal name is shown, and the WhatsApp name.
const props = defineProps({
  contact: { type: Object, default: null },
  // Also shows the internal name, for places whose title is the name.
  withInternal: { type: Boolean, default: false },
});

const { t } = useI18n();

const ICONS = {
  internal: 'i-lucide-lock',
  name: 'i-lucide-id-card',
  whatsapp: 'i-ri-whatsapp-line',
};

const items = computed(() => {
  const names = contactNames(props.contact);
  if (!props.withInternal) return names.others;
  return [
    ...(names.internal ? [{ type: 'internal', value: names.internal }] : []),
    ...(names.whatsapp && names.whatsapp !== names.name
      ? [{ type: 'whatsapp', value: names.whatsapp }]
      : []),
  ];
});

const hint = type => t(`CONTACT_NAMES.HINTS.${type.toUpperCase()}`);
</script>

<template>
  <span
    v-if="items.length"
    class="flex flex-wrap items-center min-w-0 text-xs gap-x-2 gap-y-0.5 text-n-slate-11"
    data-testid="contact-other-names"
  >
    <span
      v-for="item in items"
      :key="item.type"
      v-tooltip.top="hint(item.type)"
      class="inline-flex items-center min-w-0 gap-1"
      :data-name-type="item.type"
    >
      <span :class="ICONS[item.type]" class="shrink-0 size-3 text-n-slate-10" />
      <span class="sr-only">{{ hint(item.type) }}:</span>
      <span class="[overflow-wrap:anywhere]">
        {{ item.type === 'whatsapp' ? `~ ${item.value}` : item.value }}
      </span>
    </span>
  </span>
</template>
