<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRouter } from 'vue-router';
import { useAccount } from 'dashboard/composables/useAccount';
import TabBar from 'dashboard/components-next/tabbar/TabBar.vue';
import { ROUTES } from '../helpers/constants';

// "Flows | Queue", on top of both screens (administrators only).
const props = defineProps({
  // ROUTES.INDEX or ROUTES.QUEUE.
  current: { type: String, required: true },
});

const { t } = useI18n();
const router = useRouter();
const { accountScopedRoute } = useAccount();

const tabs = computed(() => [
  { route: ROUTES.INDEX, label: t('CRM_FOLLOWUPS.TABS.FLOWS') },
  { route: ROUTES.QUEUE, label: t('CRM_FOLLOWUPS.TABS.QUEUE') },
]);
const activeTab = computed(() =>
  tabs.value.findIndex(tab => tab.route === props.current)
);

const onTab = tab => {
  if (tab.route !== props.current) router.push(accountScopedRoute(tab.route));
};
</script>

<template>
  <div class="max-w-full overflow-x-auto">
    <TabBar
      :tabs="tabs"
      :initial-active-tab="activeTab"
      data-test="followup-tabs"
      @tab-changed="onTab"
    />
  </div>
</template>
