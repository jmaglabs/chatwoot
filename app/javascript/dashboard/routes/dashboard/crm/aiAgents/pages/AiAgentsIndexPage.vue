<script setup>
import { computed, onBeforeMount, onMounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute, useRouter } from 'vue-router';
import { useAlert } from 'dashboard/composables';
import { useAccount } from 'dashboard/composables/useAccount';
import CrmAiAgentsAPI from 'dashboard/api/crmAiAgents';
import Button from 'dashboard/components-next/button/Button.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import AiSetupWarning from '../components/AiSetupWarning.vue';
import CrmKnowledgeBase from '../components/CrmKnowledgeBase.vue';
import CrmAiCosts from '../../../settings/crmAi/Index.vue';
import CrmPageLayout from '../../components/CrmPageLayout.vue';
import { ALERTS_ROUTE } from '../../alerts/alerts.routes';
import {
  AI_SETTINGS_ROUTE,
  OLD_HANDOFFS_TAB,
  OLD_PROVIDER_TAB,
  ROUTES,
  TABS,
  TAB_LIST,
  apiErrorMessage,
  channelName,
} from '../helpers';

// Internal AI agents (triage and specialists), the knowledge base they all
// read and the AI costs and optional limit (the account's own AI key is in
// Settings > Inteligência artificial). The conversations they passed to
// people are in the Central de alertas. External bots (webhook, API or MCP)
// stay in Settings > Bots; each inbox uses one or the other.
const { t } = useI18n();
const route = useRoute();
const router = useRouter();
const { accountScopedRoute } = useAccount();

const agents = ref([]);
const isLoading = ref(true);
const hasError = ref(false);
const confirmingId = ref(null);
const busyId = ref(null);

const TAB_LABELS = {
  [TABS.AGENTS]: () => t('CRM_AI_AGENTS.TABS.AGENTS'),
  [TABS.KNOWLEDGE]: () => t('CRM_AI_AGENTS.TABS.KNOWLEDGE'),
  [TABS.COSTS]: () => t('CRM_AI_AGENTS.TABS.COSTS'),
};

const activeTab = computed(() =>
  TAB_LIST.includes(route.query?.tab) ? route.query.tab : TABS.AGENTS
);

const selectTab = tab =>
  router.replace({ ...route, query: { ...route.query, tab } });

const tabLabel = tab => TAB_LABELS[tab]();

// The setup warning reads the settings once: reload it after a save.
const settingsVersion = ref(0);
const settingsChanged = () => {
  settingsVersion.value += 1;
};

const load = async () => {
  isLoading.value = true;
  hasError.value = false;
  try {
    const { data } = await CrmAiAgentsAPI.get();
    agents.value = data.payload || [];
  } catch (error) {
    hasError.value = true;
  } finally {
    isLoading.value = false;
  }
};

const openAgent = agent =>
  router.push(accountScopedRoute(ROUTES.EDIT, { agentId: agent.id }));

const removeAgent = async agent => {
  busyId.value = agent.id;
  try {
    await CrmAiAgentsAPI.delete(agent.id);
    agents.value = agents.value.filter(item => item.id !== agent.id);
    useAlert(t('CRM_AI_AGENTS.LIST.DELETED'));
  } catch (error) {
    useAlert(apiErrorMessage(error, t('CRM_AI_AGENTS.GENERIC_ERROR')));
  } finally {
    busyId.value = null;
    confirmingId.value = null;
  }
};

const inboxesText = agent =>
  agent.inboxes?.length
    ? agent.inboxes
        .map(inbox => `${inbox.name} (${channelName(inbox.channel_type)})`)
        .join(', ')
    : t('CRM_AI_AGENTS.LIST.NO_INBOXES');

const routesText = agent =>
  agent.routes?.length
    ? t('CRM_AI_AGENTS.LIST.ROUTES', {
        names: agent.routes.map(item => item.name).join(', '),
      })
    : '';

const roleLabel = agent =>
  agent.role === 'triage'
    ? t('CRM_AI_AGENTS.ROLES.TRIAGE')
    : t('CRM_AI_AGENTS.ROLES.SPECIALIST');

// Old links to the handoffs tab open the Central de alertas; to the provider
// tab, Settings > Inteligência artificial.
onBeforeMount(() => {
  if (route.query?.tab === OLD_HANDOFFS_TAB) {
    router.replace(accountScopedRoute(ALERTS_ROUTE));
  } else if (route.query?.tab === OLD_PROVIDER_TAB) {
    router.replace(accountScopedRoute(AI_SETTINGS_ROUTE));
  }
});

onMounted(load);
</script>

<template>
  <CrmPageLayout
    :title="t('CRM_AI_AGENTS.TITLE')"
    :description="t('CRM_AI_AGENTS.DESCRIPTION')"
  >
    <template #actions>
      <Button
        data-testid="ai-agent-new"
        :label="t('CRM_AI_AGENTS.LIST.CREATE')"
        icon="i-lucide-plus"
        size="sm"
        type="button"
        @click="router.push(accountScopedRoute(ROUTES.NEW))"
      />
    </template>

    <AiSetupWarning :key="settingsVersion" />

    <nav
      class="flex flex-wrap gap-1 border-b border-n-weak"
      :aria-label="t('CRM_AI_AGENTS.TITLE')"
    >
      <button
        v-for="tab in TAB_LIST"
        :key="tab"
        type="button"
        :data-testid="`ai-tab-${tab}`"
        :aria-current="activeTab === tab ? 'page' : undefined"
        class="px-3 py-2 -mb-px text-sm border-b-2"
        :class="
          activeTab === tab
            ? 'border-n-brand text-n-slate-12 font-medium'
            : 'border-transparent text-n-slate-11 hover:text-n-slate-12'
        "
        @click="selectTab(tab)"
      >
        {{ tabLabel(tab) }}
      </button>
    </nav>

    <CrmAiCosts v-if="activeTab === TABS.COSTS" @saved="settingsChanged" />
    <CrmKnowledgeBase v-else-if="activeTab === TABS.KNOWLEDGE" />
    <div v-else-if="isLoading" class="flex justify-center py-10">
      <Spinner />
    </div>
    <div
      v-else-if="hasError"
      class="flex flex-col items-center gap-3 py-10 text-center"
    >
      <p role="alert" class="mb-0 text-sm text-n-ruby-11">
        {{ t('CRM_AI_AGENTS.LOAD_ERROR') }}
      </p>
      <Button
        :label="t('CRM_AI_AGENTS.RETRY')"
        variant="faded"
        size="sm"
        type="button"
        @click="load"
      />
    </div>
    <template v-else>
      <section class="flex flex-col gap-3">
        <p
          v-if="!agents.length"
          data-testid="ai-agents-empty"
          class="py-6 mb-0 text-sm text-center text-n-slate-11"
        >
          {{ t('CRM_AI_AGENTS.LIST.EMPTY') }}
        </p>
        <ul
          v-else
          class="flex flex-col m-0 list-none border divide-y rounded-xl border-n-weak divide-n-weak"
        >
          <li
            v-for="agent in agents"
            :key="agent.id"
            data-testid="ai-agent-row"
            class="flex flex-wrap items-center gap-3 px-4 py-3"
          >
            <button
              type="button"
              class="flex flex-col flex-1 min-w-0 gap-1 text-start"
              @click="openAgent(agent)"
            >
              <span class="flex items-center gap-2">
                <span class="text-sm font-medium truncate text-n-slate-12">
                  {{ agent.name }}
                </span>
                <span
                  data-testid="ai-agent-role"
                  class="px-2 py-0.5 text-xs rounded-full"
                  :class="
                    agent.role === 'triage'
                      ? 'bg-n-violet-3 text-n-violet-11'
                      : 'bg-n-teal-3 text-n-teal-11'
                  "
                >
                  {{ roleLabel(agent) }}
                </span>
              </span>
              <span class="text-xs truncate text-n-slate-11">
                {{ inboxesText(agent) }}
              </span>
              <span
                v-if="routesText(agent)"
                data-testid="ai-agent-routes"
                class="text-xs truncate text-n-slate-11"
              >
                {{ routesText(agent) }}
              </span>
            </button>
            <template v-if="confirmingId === agent.id">
              <span class="text-xs text-n-ruby-11">
                {{ t('CRM_AI_AGENTS.LIST.CONFIRM_DELETE') }}
              </span>
              <Button
                data-testid="ai-agent-confirm-delete"
                :label="t('CRM_AI_AGENTS.LIST.DELETE')"
                color="ruby"
                size="sm"
                type="button"
                :is-loading="busyId === agent.id"
                @click="removeAgent(agent)"
              />
              <Button
                :label="t('CRM_AI_AGENTS.CANCEL')"
                variant="faded"
                color="slate"
                size="sm"
                type="button"
                @click="confirmingId = null"
              />
            </template>
            <Button
              v-else
              data-testid="ai-agent-delete"
              :aria-label="t('CRM_AI_AGENTS.LIST.DELETE')"
              icon="i-lucide-trash-2"
              variant="ghost"
              color="slate"
              size="sm"
              type="button"
              @click="confirmingId = agent.id"
            />
          </li>
        </ul>
      </section>
    </template>
  </CrmPageLayout>
</template>
