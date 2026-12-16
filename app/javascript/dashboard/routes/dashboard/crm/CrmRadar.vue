<script setup>
import { computed, nextTick, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAccount } from 'dashboard/composables/useAccount';
import { useAbortableRequest } from 'dashboard/composables/useAbortableRequest';
import CrmRadarAPI from 'dashboard/api/crmRadar';
import Button from 'dashboard/components-next/button/Button.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import TabBar from 'dashboard/components-next/tabbar/TabBar.vue';
import BaseTable from 'dashboard/components-next/table/BaseTable.vue';
import BaseTableRow from 'dashboard/components-next/table/BaseTableRow.vue';
import BaseTableCell from 'dashboard/components-next/table/BaseTableCell.vue';
import CrmPageLayout from './components/CrmPageLayout.vue';
import CrmEmptyState from './components/CrmEmptyState.vue';
import ReminderDialog from 'dashboard/components-next/ConversationReminders/ReminderDialog.vue';

const { t, locale } = useI18n();
const { accountId, accountScopedRoute } = useAccount();
const { run, isPending } = useAbortableRequest();
const thresholds = [4, 24, 48];
const hours = ref(24);
const rows = ref([]);
const nextPage = ref(null);
const loadError = ref(false);
const reminderDialogRef = ref(null);
const reminderConversation = ref(null);
const tabs = computed(() =>
  thresholds.map(threshold => ({
    key: threshold,
    label: t('CRM_RADAR.HOURS', { hours: threshold }),
  }))
);
const tableHeaders = computed(() => [
  t('CRM_RADAR.CONTACT'),
  t('CRM_RADAR.ASSIGNEE'),
  '',
]);
const dateFormat = computed(
  () =>
    new Intl.DateTimeFormat(locale.value.replace('_', '-'), {
      dateStyle: 'short',
      timeStyle: 'short',
    })
);

async function load(page = 1) {
  loadError.value = false;
  if (page === 1) {
    rows.value = [];
    nextPage.value = null;
  }
  try {
    const response = await run(signal =>
      CrmRadarAPI.list({ hours: hours.value, page }, signal)
    );
    if (!response) return;
    const items = new Map(rows.value.map(row => [row.id, row]));
    response.data.payload.forEach(row => items.set(row.id, row));
    rows.value = [...items.values()];
    nextPage.value = response.data.next_page;
  } catch {
    loadError.value = true;
  }
}

function openReminder(row) {
  reminderConversation.value = row;
  nextTick(() => reminderDialogRef.value?.open());
}

watch([accountId, hours], () => load(), { immediate: true });
</script>

<template>
  <CrmPageLayout
    :title="t('CRM_RADAR.TITLE')"
    :description="t('CRM_RADAR.DESCRIPTION')"
  >
    <template #tabs>
      <span class="text-sm text-n-slate-11">{{ t('CRM_RADAR.WAIT') }}</span>
      <TabBar
        :tabs="tabs"
        :initial-active-tab="thresholds.indexOf(hours)"
        @tab-changed="hours = $event.key"
      />
    </template>

    <BaseTable v-if="rows.length" :headers="tableHeaders" :items="rows">
      <template #row="{ items }">
        <BaseTableRow v-for="row in items" :key="row.id" :item="row">
          <BaseTableCell class="w-full">
            <div class="flex flex-col min-w-0 gap-0.5">
              <RouterLink
                :to="
                  accountScopedRoute('inbox_conversation', {
                    conversation_id: row.id,
                  })
                "
                class="font-medium text-n-slate-12 hover:underline"
              >
                {{
                  row.contact_name ||
                  t('CRM_CASES.CONVERSATION', { id: row.id })
                }}
              </RouterLink>
              <span class="text-sm text-n-slate-11">
                {{
                  t('CRM_RADAR.WAITING_SINCE', {
                    date: dateFormat.format(new Date(row.waiting_since)),
                  })
                }}
              </span>
            </div>
          </BaseTableCell>
          <BaseTableCell class="whitespace-nowrap">
            <span class="text-n-slate-11">
              {{ row.assignee_name || t('CRM_RADAR.UNASSIGNED') }}
            </span>
          </BaseTableCell>
          <BaseTableCell align="end">
            <div class="flex flex-wrap items-center justify-end gap-2">
              <Button
                size="xs"
                variant="ghost"
                color="slate"
                icon="i-lucide-alarm-clock"
                :label="t('CRM_REMINDERS.RADAR_ACTION')"
                @click="openReminder(row)"
              />
              <RouterLink
                :to="
                  accountScopedRoute(
                    'crm_case_new',
                    {},
                    { conversation: row.id }
                  )
                "
                class="text-sm whitespace-nowrap text-n-blue-11 hover:underline"
              >
                {{ t('CRM_CASES.NEW') }}
              </RouterLink>
            </div>
          </BaseTableCell>
        </BaseTableRow>
      </template>
    </BaseTable>
    <Spinner v-if="isPending" class="self-center" />
    <template v-else-if="loadError">
      <p role="alert" class="mb-0 text-sm text-n-ruby-11">
        {{ t('CRM_RADAR.ERROR') }}
      </p>
      <Button
        :label="t('CRM_CASES.RETRY')"
        class="self-start"
        @click="load()"
      />
    </template>
    <CrmEmptyState
      v-else-if="!rows.length"
      icon="i-lucide-radar"
      :title="t('CRM_RADAR.EMPTY')"
      :hint="t('CRM_RADAR.EMPTY_HINT')"
    />
    <Button
      v-else-if="nextPage"
      :label="t('CRM_CASES.MORE')"
      variant="ghost"
      class="self-center"
      @click="load(nextPage)"
    />
    <ReminderDialog
      ref="reminderDialogRef"
      :conversation-id="reminderConversation?.id || ''"
      :inbox-id="reminderConversation?.inbox_id"
    />
  </CrmPageLayout>
</template>
