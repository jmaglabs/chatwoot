<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import TabBar from 'dashboard/components-next/tabbar/TabBar.vue';
import {
  REPORT_CHANNEL_SCOPES,
  reportChannelScope,
  setReportChannelScope,
} from 'dashboard/helper/reportChannelScope';

const { t } = useI18n();

const tabs = computed(() => [
  { key: 'channels', label: t('REPORT_CHANNEL_SCOPE.CHANNELS') },
  { key: 'email', label: t('REPORT_CHANNEL_SCOPE.EMAIL') },
  { key: 'all', label: t('REPORT_CHANNEL_SCOPE.ALL') },
]);

const activeIndex = computed(() =>
  REPORT_CHANNEL_SCOPES.indexOf(reportChannelScope.value)
);

const onChange = tab => setReportChannelScope(tab.key);
</script>

<template>
  <div
    class="flex flex-wrap items-center min-w-0 gap-x-2 gap-y-1"
    role="group"
    :aria-label="t('REPORT_CHANNEL_SCOPE.LABEL')"
    data-testid="report-channel-scope"
  >
    <span class="text-sm text-n-slate-11 whitespace-nowrap">
      {{ t('REPORT_CHANNEL_SCOPE.LABEL') }}
    </span>
    <TabBar
      :tabs="tabs"
      :initial-active-tab="activeIndex"
      @tab-changed="onChange"
    />
  </div>
</template>
