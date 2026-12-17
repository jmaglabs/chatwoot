<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { reportChannelScope } from 'dashboard/helper/reportChannelScope';
import ReportHeader from './components/ReportHeader.vue';
import ConversationHeatmapContainer from './components/heatmaps/ConversationHeatmapContainer.vue';
import ResolutionHeatmapContainer from './components/heatmaps/ResolutionHeatmapContainer.vue';
import AgentLiveReportContainer from './components/AgentLiveReportContainer.vue';
import TeamLiveReportContainer from './components/TeamLiveReportContainer.vue';
import StatsLiveReportsContainer from './components/StatsLiveReportsContainer.vue';
import EmailLiveOverview from './components/email/EmailLiveOverview.vue';

const { t } = useI18n();

// "E-mail" shows what matters for email (waiting for an answer, sent, failed)
// instead of the chat cards (open conversations, who is online).
const isEmail = computed(() => reportChannelScope.value === 'email');
</script>

<template>
  <ReportHeader :header-title="t('OVERVIEW_REPORTS.HEADER')" />
  <div v-if="isEmail" class="flex flex-col gap-4 pb-6">
    <EmailLiveOverview />
    <ConversationHeatmapContainer
      :title="t('REPORT_SECTIONS.EMAIL_LIVE.HEATMAP')"
    />
    <ResolutionHeatmapContainer />
  </div>
  <div v-else class="flex flex-col gap-4 pb-6">
    <StatsLiveReportsContainer />
    <ConversationHeatmapContainer />
    <ResolutionHeatmapContainer />
    <AgentLiveReportContainer />
    <TeamLiveReportContainer />
  </div>
</template>
