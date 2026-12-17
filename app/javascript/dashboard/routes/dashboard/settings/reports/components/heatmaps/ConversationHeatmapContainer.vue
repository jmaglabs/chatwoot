<script setup>
import { computed } from 'vue';
import BaseHeatmapContainer from './BaseHeatmapContainer.vue';
import { useI18n } from 'vue-i18n';

// title: another name for the card (the email overview calls it "Tráfego de e-mail").
const props = defineProps({
  title: { type: String, default: '' },
});

const { t } = useI18n();
const heading = computed(
  () => props.title || t('OVERVIEW_REPORTS.CONVERSATION_HEATMAP.HEADER')
);
</script>

<template>
  <BaseHeatmapContainer
    metric="conversations_count"
    :title="heading"
    download-title="conversation_heatmap"
    download-action="downloadAccountConversationHeatmap"
  />
</template>
