<script setup>
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAccount } from 'dashboard/composables/useAccount';
import { usePolicy } from 'dashboard/composables/usePolicy';
import { ATTENDANCE_PERMISSIONS } from 'dashboard/constants/permissions';
import SupportCasesAPI from 'dashboard/api/supportCases';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import { ATTENDANCE_ROUTE } from '../attendance/attendance.routes';
import { CASE_ROUTE } from '../supportCaseRoutes';

// "Cases" block of the conversation sidebar: how many cases the AI opened in
// this conversation are still open, the latest ones, and a link to them in the
// Atendimento. Only the AI agent opens cases, so there is no "new".
const props = defineProps({
  // Display id of the conversation, as in the address of the page.
  conversationId: { type: [Number, String], required: true },
});

const MAX_LISTED = 3;

const { t } = useI18n();
const { accountScopedRoute } = useAccount();
const { can } = usePolicy();

const cases = ref([]);
const hasMore = ref(false);
const isLoading = ref(false);
const hasLoaded = ref(false);
const hasError = ref(false);
let loadCount = 0;

const countLabel = computed(() =>
  hasMore.value ? `${cases.value.length}+` : String(cases.value.length)
);
const listedCases = computed(() => cases.value.slice(0, MAX_LISTED));
const listRoute = computed(() =>
  accountScopedRoute(
    ATTENDANCE_ROUTE,
    {},
    { tab: 'guidance', type: 'case', conversation: props.conversationId }
  )
);
const caseRoute = item => accountScopedRoute(CASE_ROUTE, { caseId: item.id });

const load = async () => {
  loadCount += 1;
  const current = loadCount;
  isLoading.value = true;
  try {
    const { data } = await SupportCasesAPI.list({
      conversation_id: props.conversationId,
    });
    if (current !== loadCount) return;
    cases.value = data.payload || [];
    hasMore.value = !!data.next_page;
    hasError.value = false;
    hasLoaded.value = true;
  } catch (error) {
    if (current !== loadCount) return;
    hasError.value = true;
  } finally {
    if (current === loadCount) isLoading.value = false;
  }
};

watch(
  () => props.conversationId,
  () => {
    cases.value = [];
    hasMore.value = false;
    hasLoaded.value = false;
    hasError.value = false;
    load();
  },
  { immediate: true }
);
</script>

<template>
  <section
    class="flex flex-col gap-2"
    aria-labelledby="crm-conversation-cases-title"
    data-test="conversation-cases"
  >
    <header class="flex items-center gap-2">
      <Icon icon="i-lucide-clipboard-list" class="size-4 text-n-slate-11" />
      <h3
        id="crm-conversation-cases-title"
        class="mb-0 text-sm font-medium text-n-slate-12"
      >
        <RouterLink
          v-if="can(ATTENDANCE_PERMISSIONS)"
          :to="listRoute"
          class="text-n-slate-12 hover:underline"
          data-test="cases-title"
        >
          {{ t('CRM_CASES.TITLE') }}
        </RouterLink>
        <template v-else>{{ t('CRM_CASES.TITLE') }}</template>
      </h3>
      <span
        v-if="hasLoaded"
        class="inline-flex items-center justify-center h-5 px-1.5 rounded-full min-w-5 bg-n-alpha-2 text-xs tabular-nums text-n-slate-11"
        data-test="cases-count"
      >
        {{ countLabel }}
      </span>
      <Spinner v-if="isLoading" :size="14" class="text-n-slate-10" />
    </header>

    <p
      v-if="hasError && !hasLoaded"
      role="alert"
      class="mb-0 text-xs text-n-ruby-11"
    >
      {{ t('CRM_CASES.PANEL.LOAD_ERROR') }}
      <button type="button" class="p-0 underline text-n-ruby-11" @click="load">
        {{ t('CRM_CASES.RETRY') }}
      </button>
    </p>
    <template v-else-if="hasLoaded">
      <p
        v-if="!cases.length"
        class="mb-0 text-xs text-n-slate-11"
        data-test="no-cases"
      >
        {{ t('CRM_CASES.PANEL.EMPTY') }}
      </p>
      <ul v-else class="flex flex-col gap-1 m-0 list-none">
        <li v-for="item in listedCases" :key="item.id" class="min-w-0">
          <RouterLink
            :to="caseRoute(item)"
            class="block text-sm break-words text-n-slate-12 hover:underline"
            data-test="case-link"
          >
            {{ item.title }}
          </RouterLink>
        </li>
        <li
          v-if="
            (hasMore || cases.length > MAX_LISTED) &&
            can(ATTENDANCE_PERMISSIONS)
          "
        >
          <RouterLink
            :to="listRoute"
            class="text-xs text-n-slate-11 hover:underline"
            data-test="all-cases"
          >
            {{ t('CRM_CASES.PANEL.SEE_ALL') }}
          </RouterLink>
        </li>
      </ul>
    </template>
  </section>
</template>
