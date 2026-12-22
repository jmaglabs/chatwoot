<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute, useRouter } from 'vue-router';
import { useLeadsView } from 'dashboard/composables/useLeadsView';
import Button from 'dashboard/components-next/button/Button.vue';

// List, board, or the page to search companies and turn them into leads.
// The search shows its name next to the icon: on a phone there is no tooltip,
// and a building icon alone went unnoticed.
const SEARCH_ROUTE = 'leads_company_search';

const { t } = useI18n();
const route = useRoute();
const router = useRouter();
const { isBoard, setView } = useLeadsView();

const isSearch = computed(() => route?.name === SEARCH_ROUTE);

const options = computed(() => [
  {
    key: 'list',
    icon: 'i-lucide-list',
    label: t('CRM_LEADS.VIEW.LIST'),
    isActive: !isSearch.value && !isBoard.value,
  },
  {
    key: 'board',
    icon: 'i-lucide-square-kanban',
    label: t('CRM_LEADS.VIEW.BOARD'),
    isActive: !isSearch.value && isBoard.value,
  },
  {
    key: 'search',
    icon: 'i-lucide-building-2',
    label: t('CRM_LEADS.VIEW.SEARCH'),
    showLabel: true,
    isActive: isSearch.value,
  },
]);

const choose = key => {
  const params = { accountId: route.params.accountId };
  if (key === 'search') {
    if (!isSearch.value) router.push({ name: SEARCH_ROUTE, params });
    return;
  }
  setView(key);
  if (isSearch.value) {
    router.push({ name: 'leads_dashboard_index', params, query: { page: 1 } });
  }
};
</script>

<template>
  <div
    role="group"
    :aria-label="t('CRM_LEADS.VIEW.LABEL')"
    class="flex items-center gap-0.5 p-0.5 rounded-lg bg-n-alpha-2"
  >
    <Button
      v-for="option in options"
      :key="option.key"
      :icon="option.icon"
      :label="option.showLabel ? option.label : ''"
      :variant="option.isActive ? 'solid' : 'ghost'"
      :color="option.isActive ? 'blue' : 'slate'"
      size="xs"
      type="button"
      :title="option.label"
      :aria-label="option.label"
      :aria-pressed="option.isActive"
      :data-testid="`leads-view-${option.key}`"
      :class="{ 'shrink-0 whitespace-nowrap': option.showLabel }"
      @click="choose(option.key)"
    />
  </div>
</template>
