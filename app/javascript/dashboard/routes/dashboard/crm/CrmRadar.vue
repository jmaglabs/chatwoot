<script setup>
import { computed, nextTick, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAccount } from 'dashboard/composables/useAccount';
import { useAbortableRequest } from 'dashboard/composables/useAbortableRequest';
import CrmRadarAPI from 'dashboard/api/crmRadar';
import Button from 'dashboard/components-next/button/Button.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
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
  <main
    class="flex min-w-0 flex-1 flex-col gap-4 overflow-auto bg-n-background p-5"
  >
    <h1 class="m-0 text-lg font-semibold">{{ t('CRM_RADAR.TITLE') }}</h1>
    <label class="flex w-fit items-center gap-3">
      {{ t('CRM_RADAR.WAIT') }}
      <select v-model.number="hours" class="m-0">
        <option
          v-for="threshold in thresholds"
          :key="threshold"
          :value="threshold"
        >
          {{ t('CRM_RADAR.HOURS', { hours: threshold }) }}
        </option>
      </select>
    </label>
    <ul
      v-if="rows.length"
      class="m-0 list-none divide-y divide-n-weak rounded-xl border border-n-weak"
    >
      <li
        v-for="row in rows"
        :key="row.id"
        class="flex flex-wrap items-center justify-between gap-3 p-3"
      >
        <div class="flex flex-col gap-1">
          <RouterLink
            :to="
              accountScopedRoute('inbox_conversation', {
                conversation_id: row.id,
              })
            "
            class="font-medium text-n-slate-12 hover:underline"
          >
            {{
              row.contact_name || t('CRM_CASES.CONVERSATION', { id: row.id })
            }}
          </RouterLink>
          <span class="text-sm text-n-slate-11">
            {{
              t('CRM_RADAR.WAITING_SINCE', {
                date: dateFormat.format(new Date(row.waiting_since)),
              })
            }}
          </span>
          <span class="text-sm text-n-slate-11">
            {{ row.assignee_name || t('CRM_KANBAN.UNASSIGNED') }}
          </span>
        </div>
        <div class="flex flex-wrap items-center gap-3">
          <Button
            size="xs"
            variant="ghost"
            color="slate"
            :label="t('CRM_REMINDERS.RADAR_ACTION')"
            @click="openReminder(row)"
          />
          <RouterLink
            :to="
              accountScopedRoute('crm_case_new', {}, { conversation: row.id })
            "
            class="text-sm text-n-blue-11 hover:underline"
          >
            {{ t('CRM_CASES.NEW') }}
          </RouterLink>
        </div>
      </li>
    </ul>
    <Spinner v-if="isPending" class="self-center" />
    <template v-else-if="loadError">
      <p role="alert" class="text-sm text-n-ruby-11">
        {{ t('CRM_RADAR.ERROR') }}
      </p>
      <Button
        :label="t('CRM_CASES.RETRY')"
        class="self-start"
        @click="load()"
      />
    </template>
    <p v-else-if="!rows.length" class="text-sm text-n-slate-11">
      {{ t('CRM_RADAR.EMPTY') }}
    </p>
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
  </main>
</template>
