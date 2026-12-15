<script setup>
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAccount } from 'dashboard/composables/useAccount';
import { useAbortableRequest } from 'dashboard/composables/useAbortableRequest';
import SupportCasesAPI from 'dashboard/api/supportCases';
import Button from 'dashboard/components-next/button/Button.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';

const { t } = useI18n();
const { accountId, route, accountScopedRoute } = useAccount();
const { run, isPending } = useAbortableRequest();
const rows = ref([]);
const status = ref('open');
const nextPage = ref(null);
const loadError = ref(false);
const conversation = computed(() => route.query.conversation);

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
  <main class="flex min-w-0 flex-1 flex-col overflow-auto bg-n-background p-5">
    <header class="mb-4 flex flex-wrap items-center justify-between gap-3">
      <h1 class="m-0 text-lg font-semibold text-n-slate-12">
        {{ t('CRM_CASES.TITLE') }}
      </h1>
      <RouterLink
        v-if="conversation"
        :to="accountScopedRoute('crm_case_new', {}, { conversation })"
        class="rounded-lg bg-n-brand px-3 py-2 text-sm text-white"
      >
        {{ t('CRM_CASES.NEW') }}
      </RouterLink>
    </header>
    <div class="mb-4 flex flex-wrap items-center gap-2">
      <Button
        v-for="filter in ['open', 'resolved']"
        :key="filter"
        :aria-pressed="status === filter"
        :label="t(filter === 'open' ? 'CRM_CASES.OPEN' : 'CRM_CASES.RESOLVED')"
        :variant="status === filter ? 'faded' : 'ghost'"
        size="sm"
        @click="status = filter"
      />
      <RouterLink
        v-if="conversation"
        :to="accountScopedRoute('crm_cases')"
        class="text-sm text-n-blue-11"
      >
        {{ t('CRM_CASES.ALL') }}
      </RouterLink>
    </div>
    <ul
      v-if="rows.length"
      class="m-0 list-none divide-y divide-n-weak rounded-xl border border-n-weak"
    >
      <li v-for="item in rows" :key="item.id">
        <RouterLink
          :to="
            accountScopedRoute(
              'crm_case',
              { caseId: item.id },
              { conversation }
            )
          "
          class="flex justify-between gap-3 p-3 hover:bg-n-alpha-2"
        >
          <span class="font-medium text-n-slate-12">{{ item.title }}</span>
          <span class="text-sm text-n-slate-11">
            {{ t('CRM_CASES.CONVERSATION', { id: item.conversation_id }) }}
          </span>
        </RouterLink>
      </li>
    </ul>
    <Spinner v-if="isPending" class="mt-4 self-center" />
    <p v-else-if="!rows.length && !loadError" class="text-sm text-n-slate-11">
      {{ t('CRM_CASES.EMPTY') }}
    </p>
    <template v-if="loadError">
      <p role="alert" class="text-sm text-n-ruby-11">
        {{ t('CRM_CASES.LOAD') }}
      </p>
      <Button
        :label="t('CRM_CASES.RETRY')"
        class="self-start"
        @click="loadCases()"
      />
    </template>
    <Button
      v-else-if="nextPage && !isPending"
      :label="t('CRM_CASES.MORE')"
      variant="ghost"
      class="mt-3 self-center"
      @click="loadCases(nextPage)"
    />
  </main>
</template>
