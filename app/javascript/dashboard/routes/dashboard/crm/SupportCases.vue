<script setup>
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAccount } from 'dashboard/composables/useAccount';
import { useAbortableRequest } from 'dashboard/composables/useAbortableRequest';
import SupportCasesAPI from 'dashboard/api/supportCases';
import Button from 'dashboard/components-next/button/Button.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import TabBar from 'dashboard/components-next/tabbar/TabBar.vue';
import BaseTable from 'dashboard/components-next/table/BaseTable.vue';
import BaseTableRow from 'dashboard/components-next/table/BaseTableRow.vue';
import BaseTableCell from 'dashboard/components-next/table/BaseTableCell.vue';
import CrmPageLayout from './components/CrmPageLayout.vue';
import CrmEmptyState from './components/CrmEmptyState.vue';

const { t } = useI18n();
const { accountId, route, accountScopedRoute } = useAccount();
const { run, isPending } = useAbortableRequest();
const rows = ref([]);
const status = ref('open');
const nextPage = ref(null);
const loadError = ref(false);
const conversation = computed(() => route.query.conversation);
const statuses = ['open', 'resolved'];
const tabs = computed(() =>
  statuses.map(key => ({
    key,
    label: t(key === 'open' ? 'CRM_CASES.OPEN' : 'CRM_CASES.RESOLVED'),
  }))
);
const tableHeaders = computed(() => [
  t('CRM_CASES.SUBJECT'),
  t('CRM_CASES.CONVERSATION_HEADER'),
  '',
]);

async function loadCases(page = 1) {
  if (page === 1) {
    rows.value = [];
    nextPage.value = null;
  }
  loadError.value = false;
  try {
    const result = await run(signal =>
      SupportCasesAPI.list(
        { status: status.value, conversation_id: conversation.value, page },
        signal
      )
    );
    if (!result) return;
    const items = new Map(rows.value.map(row => [row.id, row]));
    result.data.payload.forEach(row => items.set(row.id, row));
    rows.value = [...items.values()];
    nextPage.value = result.data.next_page;
  } catch {
    loadError.value = true;
  }
}

watch([accountId, status, conversation], () => loadCases(), {
  immediate: true,
});
</script>

<template>
  <CrmPageLayout
    :title="t('CRM_CASES.TITLE')"
    :description="t('CRM_CASES.DESCRIPTION')"
  >
    <template #tabs>
      <TabBar
        :tabs="tabs"
        :initial-active-tab="statuses.indexOf(status)"
        @tab-changed="status = $event.key"
      />
      <RouterLink
        v-if="conversation"
        :to="accountScopedRoute('crm_cases')"
        class="text-sm text-n-blue-11 hover:underline"
      >
        {{ t('CRM_CASES.ALL') }}
      </RouterLink>
    </template>
    <template v-if="conversation" #actions>
      <RouterLink
        :to="accountScopedRoute('crm_case_new', {}, { conversation })"
        class="inline-flex items-center h-8 px-3 text-sm font-medium text-white rounded-lg bg-n-brand hover:bg-n-blue-10"
      >
        {{ t('CRM_CASES.NEW') }}
      </RouterLink>
    </template>

    <BaseTable v-if="rows.length" :headers="tableHeaders" :items="rows">
      <template #row="{ items }">
        <BaseTableRow v-for="item in items" :key="item.id" :item="item">
          <BaseTableCell class="w-full">
            <RouterLink
              :to="
                accountScopedRoute(
                  'crm_case',
                  { caseId: item.id },
                  { conversation }
                )
              "
              class="font-medium break-words text-n-slate-12 hover:underline"
            >
              {{ item.title }}
            </RouterLink>
          </BaseTableCell>
          <BaseTableCell class="whitespace-nowrap">
            <span class="text-n-slate-11">
              {{ t('CRM_CASES.CONVERSATION', { id: item.conversation_id }) }}
            </span>
          </BaseTableCell>
          <BaseTableCell align="end">
            <span
              class="i-lucide-chevron-right size-4 text-n-slate-10 rtl:rotate-180"
            />
          </BaseTableCell>
        </BaseTableRow>
      </template>
    </BaseTable>
    <Spinner v-if="isPending" class="self-center" />
    <template v-else-if="loadError">
      <p role="alert" class="mb-0 text-sm text-n-ruby-11">
        {{ t('CRM_CASES.LOAD') }}
      </p>
      <Button
        :label="t('CRM_CASES.RETRY')"
        class="self-start"
        @click="loadCases()"
      />
    </template>
    <CrmEmptyState
      v-else-if="!rows.length"
      icon="i-lucide-clipboard-list"
      :title="t('CRM_CASES.EMPTY')"
      :hint="t('CRM_CASES.EMPTY_HINT')"
    />
    <Button
      v-else-if="nextPage"
      :label="t('CRM_CASES.MORE')"
      variant="ghost"
      class="self-center"
      @click="loadCases(nextPage)"
    />
  </CrmPageLayout>
</template>
