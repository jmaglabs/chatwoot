<script setup>
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAccount } from 'dashboard/composables/useAccount';
import { useAbortableRequest } from 'dashboard/composables/useAbortableRequest';
import ConversationRemindersAPI from 'dashboard/api/conversationReminders';
import { groupReminders } from './reminderHelpers';
import Button from 'dashboard/components-next/button/Button.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import ReminderListRow from 'dashboard/components-next/ConversationReminders/ReminderListRow.vue';

const { t } = useI18n();
const { accountId } = useAccount();
const { run, isPending } = useAbortableRequest();

const scope = ref('mine');
const statusFilter = ref('pending');
const rows = ref([]);
const nextPage = ref(null);
const loadError = ref(false);

const scopeOptions = computed(() => [
  { value: 'mine', label: t('CRM_REMINDERS.PAGE.SCOPES.MINE') },
  { value: 'created', label: t('CRM_REMINDERS.PAGE.SCOPES.CREATED') },
]);
const statusOptions = computed(() => [
  {
    value: 'pending',
    label: t('CRM_REMINDERS.PAGE.STATUS_FILTERS.PENDING'),
  },
  { value: 'done', label: t('CRM_REMINDERS.PAGE.STATUS_FILTERS.DONE') },
]);

function groupLabel(key) {
  if (key === 'overdue') return t('CRM_REMINDERS.PAGE.GROUPS.OVERDUE');
  if (key === 'today') return t('CRM_REMINDERS.PAGE.GROUPS.TODAY');
  return t('CRM_REMINDERS.PAGE.GROUPS.UPCOMING');
}

const groups = computed(() =>
  groupReminders(rows.value, new Date()).map(group => ({
    ...group,
    label: groupLabel(group.key),
  }))
);

async function load(page = 1) {
  loadError.value = false;
  if (page === 1) {
    rows.value = [];
    nextPage.value = null;
  }
  try {
    const response = await run(signal =>
      ConversationRemindersAPI.list(
        {
          scope: scope.value,
          status: statusFilter.value,
          page,
        },
        signal
      )
    );
    if (!response) return;
    const items = new Map(rows.value.map(row => [row.id, row]));
    (response.data.payload || []).forEach(row => items.set(row.id, row));
    rows.value = [...items.values()];
    nextPage.value = response.data.next_page;
  } catch {
    loadError.value = true;
  }
}

watch([accountId, scope, statusFilter], () => load(), { immediate: true });
</script>

<template>
  <main
    class="flex min-w-0 flex-1 flex-col gap-4 overflow-auto bg-n-background p-5"
  >
    <h1 class="m-0 text-lg font-semibold text-n-slate-12">
      {{ t('CRM_REMINDERS.TITLE') }}
    </h1>

    <div class="flex flex-wrap gap-4">
      <div class="flex flex-wrap gap-2" role="group">
        <Button
          v-for="option in scopeOptions"
          :key="option.value"
          size="sm"
          :variant="scope === option.value ? 'faded' : 'ghost'"
          :color="scope === option.value ? 'blue' : 'slate'"
          :aria-pressed="scope === option.value"
          :label="option.label"
          @click="scope = option.value"
        />
      </div>
      <div class="flex flex-wrap gap-2" role="group">
        <Button
          v-for="option in statusOptions"
          :key="option.value"
          size="sm"
          :variant="statusFilter === option.value ? 'faded' : 'ghost'"
          :color="statusFilter === option.value ? 'blue' : 'slate'"
          :aria-pressed="statusFilter === option.value"
          :label="option.label"
          @click="statusFilter = option.value"
        />
      </div>
    </div>

    <Spinner v-if="isPending" class="self-center" />

    <template v-else-if="loadError">
      <p role="alert" class="m-0 text-sm text-n-ruby-11">
        {{ t('CRM_REMINDERS.LOAD_ERROR') }}
      </p>
      <Button
        class="self-start"
        :label="t('CRM_REMINDERS.RETRY')"
        @click="load()"
      />
    </template>

    <template v-else-if="rows.length">
      <template v-if="statusFilter === 'pending'">
        <section
          v-for="group in groups"
          :key="group.key"
          class="flex flex-col gap-2"
        >
          <h2
            class="m-0 text-sm font-semibold"
            :class="
              group.key === 'overdue' ? 'text-n-amber-11' : 'text-n-slate-11'
            "
          >
            {{ group.label }}
          </h2>
          <ul
            class="m-0 list-none divide-y divide-n-weak rounded-xl border border-n-weak p-0"
          >
            <ReminderListRow
              v-for="reminder in group.items"
              :key="reminder.id"
              :reminder="reminder"
              @changed="load()"
            />
          </ul>
        </section>
      </template>
      <ul
        v-else
        class="m-0 list-none divide-y divide-n-weak rounded-xl border border-n-weak p-0"
      >
        <ReminderListRow
          v-for="reminder in rows"
          :key="reminder.id"
          :reminder="reminder"
          @changed="load()"
        />
      </ul>
      <Button
        v-if="nextPage"
        :label="t('CRM_REMINDERS.MORE')"
        variant="ghost"
        class="self-center"
        @click="load(nextPage)"
      />
    </template>

    <p v-else class="m-0 text-sm text-n-slate-11">
      {{
        statusFilter === 'pending'
          ? t('CRM_REMINDERS.EMPTY_PENDING')
          : t('CRM_REMINDERS.EMPTY_DONE')
      }}
    </p>
  </main>
</template>
