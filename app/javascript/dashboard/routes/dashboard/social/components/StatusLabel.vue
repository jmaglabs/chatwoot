<script setup>
// Where a post made here is, as a whole or on one network.
import { useI18n } from 'vue-i18n';
import Label from 'dashboard/components-next/label/Label.vue';

defineProps({
  status: { type: String, required: true },
});

const COLORS = {
  scheduled: 'blue',
  publishing: 'amber',
  published: 'teal',
  failed: 'ruby',
  unconfirmed: 'amber',
};

const { t } = useI18n();
</script>

<template>
  <!-- eslint-disable @intlify/vue-i18n/no-dynamic-keys -->
  <Label
    compact
    :color="COLORS[status]"
    :label="t(`SOCIAL_MEDIA.PUBLICATION.STATUS.${status.toUpperCase()}`)"
  />
  <!-- eslint-enable @intlify/vue-i18n/no-dynamic-keys -->
</template>
