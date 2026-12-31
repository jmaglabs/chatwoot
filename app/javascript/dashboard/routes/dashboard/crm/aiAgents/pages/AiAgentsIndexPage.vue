<script setup>
import { onMounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRouter } from 'vue-router';
import { useAlert } from 'dashboard/composables';
import { useAccount } from 'dashboard/composables/useAccount';
import { useSocialAccess } from 'dashboard/composables/useSocialAccess';
import { useAdmin } from 'dashboard/composables/useAdmin';
import CrmAiAgentsAPI from 'dashboard/api/crmAiAgents';
import Button from 'dashboard/components-next/button/Button.vue';
import ScreenTabs from 'dashboard/components-next/screenTabs/ScreenTabs.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import Switch from 'dashboard/components-next/switch/Switch.vue';
import AiSetupWarning from '../components/AiSetupWarning.vue';
import CommentAgentCard from '../components/CommentAgentCard.vue';
import CrmPageLayout from '../../components/CrmPageLayout.vue';
import { choiceName } from '../../../settings/crmAi/helpers';
import { MCP_ROUTE, ROUTES, apiErrorMessage, channelName } from '../helpers';

// Internal AI agents. The routers that choose between them, the knowledge base
// they all read and the costs are pages of their own, the keys of the AI
// providers are in Settings > Inteligência artificial and the conversations they
// passed to people are in Atendimento. External bots (webhook, API or
// MCP) stay in Settings > Bots; each inbox uses one or the other. The access
// for an external AI to configure these agents is in Settings > Integrations >
// API e MCP; this page only points there.
const { t } = useI18n();
const router = useRouter();
const { accountScopedRoute } = useAccount();
// The setup guide and the access for an external AI (MCP) stay with
// administrators.
const { isAdmin } = useAdmin();
// The comment agent only makes sense with an inbox whose posts have comments.
const { hasSocialInbox } = useSocialAccess();

const agents = ref([]);
const isLoading = ref(true);
const hasError = ref(false);
const confirmingId = ref(null);
const busyId = ref(null);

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

const toggleEnabled = async (agent, enabled) => {
  busyId.value = agent.id;
  try {
    const { data } = await CrmAiAgentsAPI.update(agent.id, { enabled });
    agents.value = agents.value.map(item =>
      item.id === agent.id ? data.payload : item
    );
    useAlert(
      enabled
        ? t('CRM_AI_AGENTS.STATUS.TURNED_ON')
        : t('CRM_AI_AGENTS.STATUS.TURNED_OFF')
    );
  } catch (error) {
    useAlert(apiErrorMessage(error, t('CRM_AI_AGENTS.GENERIC_ERROR')));
  } finally {
    busyId.value = null;
  }
};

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

// Where it answers: in its own inboxes, by the choice of a router, or nowhere.
const placesText = agent => {
  const places = (agent.inboxes || []).map(
    inbox => `${inbox.name} (${channelName(inbox.channel_type)})`
  );
  if (agent.routers?.length) {
    places.push(
      t('CRM_AI_AGENTS.LIST.ROUTERS', {
        names: agent.routers.map(item => item.name).join(', '),
      })
    );
  }
  return places.join(' · ') || t('CRM_AI_AGENTS.LIST.NO_INBOXES');
};

const routesText = agent =>
  agent.routes?.length
    ? t('CRM_AI_AGENTS.LIST.ROUTES', {
        names: agent.routes.map(item => item.name).join(', '),
      })
    : '';

const draftLabel = agent =>
  agent.draft_by_mcp
    ? t('CRM_AI_AGENTS.MCP.DRAFT_BY', { name: agent.draft_by_mcp })
    : t('CRM_AI_AGENTS.STATUS.DRAFT');

const modelText = agent =>
  [choiceName(t, agent.provider), agent.model].filter(Boolean).join(' · ') ||
  t('CRM_AI_AGENTS.LIST.NO_MODEL');

onMounted(load);
</script>

<template>
  <CrmPageLayout
    :title="t('CRM_AI_AGENTS.TITLE')"
    :description="t('CRM_AI_AGENTS.DESCRIPTION')"
  >
    <template #tabs>
      <ScreenTabs group="agents" />
    </template>
    <template #actions>
      <Button
        v-if="isAdmin"
        data-testid="ai-agent-setup"
        :label="t('CRM_SETUP.OPEN')"
        icon="i-lucide-list-checks"
        slate
        faded
        size="sm"
        type="button"
        @click="router.push(accountScopedRoute(ROUTES.SETUP))"
      />
      <Button
        data-testid="ai-agent-new"
        :label="t('CRM_AI_AGENTS.LIST.CREATE')"
        icon="i-lucide-plus"
        size="sm"
        type="button"
        @click="router.push(accountScopedRoute(ROUTES.NEW))"
      />
    </template>

    <AiSetupWarning />
    <CommentAgentCard v-if="hasSocialInbox" />

    <div v-if="isLoading" class="flex justify-center py-10">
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
        <div
          v-if="!agents.length"
          class="flex flex-col items-center gap-3 py-6 text-center"
        >
          <p
            data-testid="ai-agents-empty"
            class="mb-0 text-sm text-n-slate-11 break-words"
          >
            {{ t('CRM_AI_AGENTS.LIST.EMPTY') }}
          </p>
          <Button
            data-testid="ai-agents-guide"
            :label="t('CRM_SETUP.GUIDE.OPEN')"
            icon="i-lucide-book-open"
            slate
            faded
            size="sm"
            type="button"
            @click="router.push(accountScopedRoute(ROUTES.SETUP_GUIDE))"
          />
        </div>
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
            <Switch
              data-testid="ai-agent-enabled"
              :model-value="agent.enabled"
              :disabled="busyId === agent.id"
              :aria-label="
                t('CRM_AI_AGENTS.STATUS.SWITCH', { name: agent.name })
              "
              @update:model-value="enabled => toggleEnabled(agent, enabled)"
            />
            <button
              type="button"
              class="flex flex-col flex-1 min-w-0 gap-1 text-start"
              @click="openAgent(agent)"
            >
              <span class="flex flex-wrap items-center gap-2">
                <span
                  class="min-w-0 text-sm font-medium break-words text-n-slate-12"
                >
                  {{ agent.name }}
                </span>
                <span
                  v-if="!agent.enabled"
                  data-testid="ai-agent-off"
                  class="px-2 py-0.5 text-xs rounded-full bg-n-slate-3 text-n-slate-11"
                >
                  {{ t('CRM_AI_AGENTS.STATUS.OFF') }}
                </span>
                <span
                  v-if="agent.has_draft"
                  data-testid="ai-agent-draft"
                  class="min-w-0 px-2 py-0.5 text-xs break-words rounded-xl bg-n-amber-3 text-n-amber-11"
                >
                  {{ draftLabel(agent) }}
                </span>
                <span
                  v-if="!agent.provider_ready"
                  data-testid="ai-agent-without-key"
                  class="px-2 py-0.5 text-xs rounded-full bg-n-amber-3 text-n-amber-11"
                >
                  {{
                    agent.provider
                      ? t('CRM_AI_AGENTS.LIST.PROVIDER_WITHOUT_KEY')
                      : t('CRM_AI_AGENTS.LIST.WITHOUT_PROVIDER')
                  }}
                </span>
              </span>
              <span class="text-xs break-words text-n-slate-11">
                {{ placesText(agent) }}
              </span>
              <span
                data-testid="ai-agent-model"
                class="text-xs break-words text-n-slate-11"
              >
                {{ modelText(agent) }}
              </span>
              <span
                v-if="routesText(agent)"
                data-testid="ai-agent-routes"
                class="text-xs break-words text-n-slate-11"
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
      <p
        v-if="isAdmin"
        data-testid="ai-mcp-hint"
        class="mt-4 mb-0 text-sm break-words text-n-slate-11"
      >
        {{ t('CRM_AI_AGENTS.MCP.MOVED_HINT') }}
        <RouterLink
          :to="accountScopedRoute(MCP_ROUTE)"
          class="font-medium underline text-n-blue-11"
        >
          {{ t('CRM_AI_AGENTS.MCP.MOVED_LINK') }}
        </RouterLink>
      </p>
    </template>
  </CrmPageLayout>
</template>
