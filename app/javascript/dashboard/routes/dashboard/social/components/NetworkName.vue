<script setup>
import { useI18n } from 'vue-i18n';
import { NETWORK_ICONS } from '../networks';

defineProps({
  network: { type: String, required: true }, // instagram or facebook
});

const { t } = useI18n();
</script>

<template>
  <span class="inline-flex items-center gap-1">
    <span :class="NETWORK_ICONS[network]" class="size-3.5 shrink-0" />
    <!-- eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys -->
    {{ t(`SOCIAL_MEDIA.NETWORKS.${network.toUpperCase()}`) }}
  </span>
</template>
