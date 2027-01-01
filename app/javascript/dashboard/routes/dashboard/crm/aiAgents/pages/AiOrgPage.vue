<script setup>
import { computed, onMounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRouter } from 'vue-router';
import { useAccount } from 'dashboard/composables/useAccount';
import { useAdmin } from 'dashboard/composables/useAdmin';
import { useRouteAccess } from 'dashboard/components-next/sidebar/provider';
import CrmAiAgentsAPI from 'dashboard/api/crmAiAgents';
import CrmAiAgentStoreAPI from 'dashboard/api/crmAiAgentStore';
import CrmAiToolsAPI from 'dashboard/api/crmAiTools';
import { AiTeamAgentsAPI } from 'dashboard/api/crmAiTeam';
import Button from 'dashboard/components-next/button/Button.vue';
import ScreenTabs from 'dashboard/components-next/screenTabs/ScreenTabs.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import AgentWork from '../components/AgentWork.vue';
import OrgAgentCard from '../components/OrgAgentCard.vue';
import CrmPageLayout from '../../components/CrmPageLayout.vue';
import { ROUTES as AI_TEAM_ROUTES } from '../../aiTeam/helpers';
import { ROUTES } from '../helpers';
import { areasOf, helpersOf, namesOf } from '../orgHelpers';

// Organograma: who does what in the AI team. The person and the team on top,
// the Agente geral, then the agents it hands tasks to, by area; the helpers of
// the Equipe de IA and the connected integrations below. It only reads.
const { t } = useI18n();
const router = useRouter();
const { accountScopedRoute } = useAccount();
const { isAdmin } = useAdmin();
const { isAllowed } = useRouteAccess();

const agents = ref([]);
const templates = ref([]);
const team = ref([]);
// Null until read: only administrators may read the tools.
const tools = ref(null);
const isLoading = ref(true);
const hasError = ref(false);
const talkingTo = ref(null);

const coordinator = computed(() =>
  team.value.find(agent => agent.kind === 'coordinator')
);
const areas = computed(() => areasOf(agents.value, templates.value));
const helpers = computed(() => helpersOf(team.value));
const connected = computed(() =>
  (tools.value || []).filter(tool => tool.enabled)
);

const areaTitle = area =>
  // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
  t(`CRM_AI_ORG.AREAS.${area.toUpperCase()}`);
const helperName = kind =>
  // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
  t(`CRM_AI_TEAM.AGENTS.${kind.toUpperCase()}.NAME`);
const usedBy = tool =>
  tool.agents?.length
    ? t('CRM_AI_ORG.USED_BY', {
        names: tool.agents.map(agent => agent.name).join(', '),
      })
    : t('CRM_AI_ORG.NOBODY');

const loadTools = async () => {
  if (!isAdmin.value) return;
  try {
    const { data } = await CrmAiToolsAPI.get();
    tools.value = data.payload || [];
  } catch (error) {
    // The rest of the chart still shows without the integrations.
    tools.value = null;
  }
};

const load = async () => {
  isLoading.value = true;
  hasError.value = false;
  try {
    const [list, store, helpersList] = await Promise.all([
      CrmAiAgentsAPI.get(),
      CrmAiAgentStoreAPI.get(),
      AiTeamAgentsAPI.get(),
      loadTools(),
    ]);
    agents.value = list.data.payload || [];
    templates.value = store.data.templates || [];
    team.value = helpersList.data.payload || [];
  } catch (error) {
    hasError.value = true;
  } finally {
    isLoading.value = false;
  }
};

const openAgent = agent =>
  router.push(accountScopedRoute(ROUTES.EDIT, { agentId: agent.id }));
const talkRoute = (kind, extra = {}) =>
  accountScopedRoute(AI_TEAM_ROUTES.CENTRAL, {}, { agente: kind, ...extra });
// Switched on, allowed to this person, and the Central de IA opens for them.
const canTalk = agent =>
  Boolean(agent.enabled && agent.allowed) && isAllowed(talkRoute(agent.kind));

onMounted(load);
</script>

<template>
  <CrmPageLayout
    :title="t('CRM_AI_ORG.TITLE')"
    :description="t('CRM_AI_ORG.DESCRIPTION')"
  >
    <template #tabs>
      <ScreenTabs group="agents" />
    </template>

    <div v-if="isLoading" class="flex justify-center py-10">
      <Spinner />
    </div>
    <div
      v-else-if="hasError"
      class="flex flex-col items-center gap-3 py-10 text-center"
    >
      <p role="alert" class="mb-0 text-sm text-n-ruby-11">
        {{ t('CRM_AI_ORG.LOAD_ERROR') }}
      </p>
      <Button
        :label="t('CRM_AI_ORG.RETRY')"
        variant="faded"
        size="sm"
        type="button"
        @click="load"
      />
    </div>
    <template v-else-if="talkingTo">
      <Button
        class="self-start"
        data-testid="org-back"
        :label="t('CRM_AI_ORG.BACK')"
        icon="i-lucide-chevron-left"
        variant="ghost"
        color="slate"
        size="sm"
        type="button"
        @click="talkingTo = null"
      />
      <AgentWork :key="talkingTo.id" :agent="talkingTo" />
    </template>
    <template v-else>
      <div class="flex flex-col items-center min-w-0">
        <div
          class="px-4 py-3 text-center rounded-xl outline outline-1 -outline-offset-1 outline-n-weak bg-n-solid-1"
          data-testid="org-people"
        >
          <p class="mb-0 text-sm font-medium text-n-slate-12">
            {{ t('CRM_AI_ORG.PEOPLE') }}
          </p>
          <p class="mb-0 text-xs break-words text-n-slate-11">
            {{ t('CRM_AI_ORG.PEOPLE_HELP') }}
          </p>
        </div>
        <div class="w-px h-5 bg-n-slate-6" aria-hidden="true" />
        <div
          v-if="coordinator"
          class="flex flex-col items-center w-full max-w-md min-w-0 gap-2 p-4 text-center rounded-xl outline outline-1 -outline-offset-1 outline-n-brand bg-n-solid-1"
          data-testid="org-coordinator"
        >
          <div class="flex flex-wrap items-center justify-center gap-2">
            <h2 class="mb-0 text-sm font-medium text-n-slate-12">
              {{ helperName('coordinator') }}
            </h2>
            <span
              class="px-2 py-0.5 text-xs rounded-full"
              :class="
                coordinator.enabled
                  ? 'bg-n-teal-3 text-n-teal-11'
                  : 'bg-n-slate-3 text-n-slate-11'
              "
              data-testid="org-coordinator-state"
            >
              {{
                coordinator.enabled ? t('CRM_AI_ORG.ON') : t('CRM_AI_ORG.OFF')
              }}
            </span>
          </div>
          <p class="mb-0 text-sm break-words text-n-slate-11">
            {{ t('CRM_AI_ORG.COORDINATOR_HELP') }}
          </p>
          <div
            v-if="coordinator.allowed"
            class="flex flex-wrap justify-center gap-2"
          >
            <RouterLink
              v-if="canTalk(coordinator)"
              :to="talkRoute('coordinator')"
              data-testid="org-coordinator-talk"
            >
              <Button
                :label="t('CRM_AI_ORG.TALK')"
                icon="i-lucide-message-square"
                size="xs"
                type="button"
              />
            </RouterLink>
            <RouterLink
              v-if="canTalk(coordinator)"
              :to="talkRoute('coordinator', { voz: '1' })"
              data-testid="org-coordinator-voice"
            >
              <Button
                :label="t('CRM_AI_ORG.TALK_VOICE')"
                icon="i-lucide-mic"
                variant="faded"
                size="xs"
                type="button"
              />
            </RouterLink>
            <RouterLink
              :to="accountScopedRoute(AI_TEAM_ROUTES.SETTINGS)"
              data-testid="org-coordinator-settings"
            >
              <Button
                :label="t('CRM_AI_ORG.SETTINGS')"
                variant="faded"
                color="slate"
                size="xs"
                type="button"
              />
            </RouterLink>
          </div>
        </div>
        <div class="w-px h-5 bg-n-slate-6" aria-hidden="true" />
      </div>

      <div
        v-if="areas.length"
        class="grid items-start grid-cols-1 gap-4 pt-4 border-t border-n-slate-6 lg:grid-cols-3"
      >
        <section
          v-for="area in areas"
          :key="area.id"
          class="flex flex-col min-w-0 gap-2"
          :data-testid="`org-area-${area.id}`"
        >
          <h2 class="mb-0 text-sm font-medium text-n-slate-12">
            {{ areaTitle(area.id) }}
          </h2>
          <ul class="flex flex-col gap-2 p-0 m-0 list-none">
            <OrgAgentCard
              v-for="agent in area.agents"
              :key="agent.id"
              :agent="agent"
              :consults="namesOf(agent.consult_agent_ids, agents)"
              @talk="talkingTo = { id: agent.id, name: agent.name }"
              @open="openAgent"
            />
          </ul>
        </section>
      </div>
      <div
        v-else
        class="flex flex-col items-center gap-2 p-6 text-center border border-dashed rounded-xl border-n-strong"
        data-testid="org-empty"
      >
        <p class="mb-0 text-sm break-words text-n-slate-11">
          {{ t('CRM_AI_ORG.EMPTY') }}
        </p>
        <RouterLink :to="accountScopedRoute(ROUTES.STORE)">
          <Button :label="t('CRM_AI_ORG.HIRE')" size="sm" type="button" />
        </RouterLink>
      </div>

      <section v-if="helpers.length" class="flex flex-col min-w-0 gap-2">
        <div class="flex flex-col min-w-0 gap-1">
          <h2 class="mb-0 text-heading-3 text-n-slate-12">
            {{ t('CRM_AI_ORG.HELPERS') }}
          </h2>
          <p class="mb-0 text-sm break-words text-n-slate-11">
            {{ t('CRM_AI_ORG.HELPERS_HELP') }}
          </p>
        </div>
        <ul
          class="grid grid-cols-1 gap-2 p-0 m-0 list-none sm:grid-cols-2 lg:grid-cols-3"
        >
          <li
            v-for="helper in helpers"
            :key="helper.kind"
            class="flex flex-wrap items-center gap-2 px-3 py-2 rounded-xl outline outline-1 -outline-offset-1 outline-n-weak"
            :data-testid="`org-helper-${helper.kind}`"
          >
            <span
              class="min-w-0 text-sm basis-full sm:basis-0 sm:flex-1 break-words text-n-slate-12"
            >
              {{ helperName(helper.kind) }}
            </span>
            <span
              class="px-2 py-0.5 text-xs rounded-full"
              :class="
                helper.enabled
                  ? 'bg-n-teal-3 text-n-teal-11'
                  : 'bg-n-slate-3 text-n-slate-11'
              "
            >
              {{ helper.enabled ? t('CRM_AI_ORG.ON') : t('CRM_AI_ORG.OFF') }}
            </span>
            <RouterLink
              v-if="helper.chat && canTalk(helper)"
              :to="talkRoute(helper.kind)"
              data-testid="org-helper-talk"
            >
              <Button
                :label="t('CRM_AI_ORG.TALK')"
                variant="faded"
                size="xs"
                type="button"
              />
            </RouterLink>
          </li>
        </ul>
        <RouterLink
          class="self-start"
          :to="accountScopedRoute(AI_TEAM_ROUTES.SETTINGS)"
        >
          <Button
            :label="t('CRM_AI_ORG.TEAM_SETTINGS')"
            variant="faded"
            color="slate"
            size="xs"
            type="button"
          />
        </RouterLink>
      </section>

      <section
        v-if="tools"
        class="flex flex-col min-w-0 gap-2"
        data-testid="org-integrations"
      >
        <div class="flex flex-col min-w-0 gap-1">
          <h2 class="mb-0 text-heading-3 text-n-slate-12">
            {{ t('CRM_AI_ORG.INTEGRATIONS') }}
          </h2>
          <p class="mb-0 text-sm break-words text-n-slate-11">
            {{ t('CRM_AI_ORG.INTEGRATIONS_HELP') }}
          </p>
        </div>
        <ul
          v-if="connected.length"
          class="flex flex-col p-0 m-0 list-none border divide-y rounded-xl border-n-weak divide-n-weak"
        >
          <li
            v-for="tool in connected"
            :key="tool.id"
            class="flex flex-col min-w-0 gap-0.5 px-3 py-2"
            data-testid="org-tool"
          >
            <span class="text-sm break-words text-n-slate-12">
              {{ tool.name }}
            </span>
            <span class="text-xs break-words text-n-slate-11">
              {{ usedBy(tool) }}
            </span>
          </li>
        </ul>
        <p v-else class="mb-0 text-sm text-n-slate-11">
          {{ t('CRM_AI_ORG.NO_INTEGRATIONS') }}
        </p>
        <RouterLink
          class="self-start"
          :to="accountScopedRoute(ROUTES.TOOLS)"
          data-testid="org-catalog"
        >
          <Button
            :label="t('CRM_AI_ORG.CATALOG')"
            icon="i-lucide-plug"
            variant="faded"
            size="sm"
            type="button"
          />
        </RouterLink>
      </section>
    </template>
  </CrmPageLayout>
</template>
