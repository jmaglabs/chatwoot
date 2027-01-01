<script setup>
import { computed, nextTick, onMounted, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute, useRouter } from 'vue-router';
import { useAlert } from 'dashboard/composables';
import { useAccount } from 'dashboard/composables/useAccount';
import { useAdmin } from 'dashboard/composables/useAdmin';
import { useSocialAccess } from 'dashboard/composables/useSocialAccess';
import { AiTeamAgentsAPI } from 'dashboard/api/crmAiTeam';
import Button from 'dashboard/components-next/button/Button.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import Switch from 'dashboard/components-next/switch/Switch.vue';
import AiTeamAgentDialog from '../components/AiTeamAgentDialog.vue';
import AiTeamPageLayout from '../components/AiTeamPageLayout.vue';
import AiTeamRelationshipCard from '../components/AiTeamRelationshipCard.vue';
import {
  AGENT_GROUPS,
  AGENT_KINDS,
  BRAIN_ROUTE,
  RATINGS_ROUTE,
  agentNameKey,
  apiError,
  keyOf,
  movedSetupOf,
} from '../helpers';

// Agentes da Equipe de IA: the agents by area, a short card each, with its
// switch (it saves at once), a summary of its autonomy and of its
// Instruções personalizadas, and "Ver detalhes e editar", which opens the
// agent's dialog: everything else is edited there and waits for Salvar.
// Agents that are not in this version show as "Em breve".
// The Relacionamento (replies to comments) is a card of Atendimento with its
// own settings and page.
// The Curador and the Treinador are set up on the Cérebro, the page of what
// they feed, and the Auditor on Avaliações: a note here says so, and an old
// ?configurar=curator|auditor link of an administrator goes there.
const { t } = useI18n();
const route = useRoute();
const router = useRouter();
const { accountScopedRoute } = useAccount();
const { isAdmin } = useAdmin();
// The Relacionamento only makes sense with an inbox whose posts have comments.
const { hasSocialInbox } = useSocialAccess();

const agents = ref([]);
const aiReady = ref(true);
const isLoading = ref(true);
const hasError = ref(false);
const saving = ref('');

const groups = computed(() =>
  AGENT_GROUPS.map(({ key, kinds }) => ({
    key,
    agents: kinds
      .map(kind => agents.value.find(agent => agent.kind === kind))
      .filter(Boolean),
  })).filter(group => group.agents.length)
);

// eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
const groupName = key => t(`CRM_AI_TEAM.GROUPS.${key}`);
// eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
const nameOf = kind => t(agentNameKey(kind));
// eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
const descriptionOf = kind =>
  t(`CRM_AI_TEAM.AGENTS.${keyOf(kind, AGENT_KINDS)}.DESCRIPTION`);

const canEdit = agent => agent.acts || agent.instructions;
// The ones only administrators ask are also switched and set only by them.
const isLocked = agent =>
  agent.permission === 'administrator' && !isAdmin.value;

// The summary of the card: how far it acts and its instructions.
const autonomySummary = agent => {
  if (agent.acts)
    // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
    return t(
      `CRM_AI_TEAM.SETTINGS.${(agent.autonomy || 'suggest').toUpperCase()}`
    );
  return agent.suggests
    ? t('CRM_AI_TEAM.SETTINGS.SUGGEST')
    : t('CRM_AI_TEAM.SETTINGS.SUMMARY.READ_ONLY');
};
const instructionsSummary = agent => {
  if (!agent.instructions) return t('CRM_AI_TEAM.SETTINGS.SUMMARY.FIXED');
  return agent.custom_instructions
    ? t('CRM_AI_TEAM.SETTINGS.SUMMARY.CUSTOM')
    : t('CRM_AI_TEAM.SETTINGS.SUMMARY.NO_CUSTOM');
};

const load = async () => {
  isLoading.value = true;
  hasError.value = false;
  try {
    const { data } = await AiTeamAgentsAPI.get();
    agents.value = data.payload || [];
    aiReady.value = data.ai_ready !== false;
  } catch (error) {
    hasError.value = true;
  } finally {
    isLoading.value = false;
  }
};

const replace = agent => {
  agents.value = agents.value.map(item =>
    item.kind === agent.kind ? agent : item
  );
};

// The switch saves at once.
const toggle = async agent => {
  saving.value = agent.kind;
  try {
    const { data } = await AiTeamAgentsAPI.update(agent.kind, {
      enabled: !agent.enabled,
    });
    replace(data);
    useAlert(t('CRM_AI_TEAM.SETTINGS.SAVED'));
  } catch (error) {
    useAlert(apiError(error, t('CRM_AI_TEAM.GENERIC_ERROR')));
  } finally {
    saving.value = '';
  }
};

// The agent's dialog.
const dialog = ref(null);
const current = ref('');
const currentAgent = computed(() =>
  agents.value.find(agent => agent.kind === current.value)
);
const openAgent = async agent => {
  current.value = agent.kind;
  await nextTick();
  dialog.value?.open();
};

// A link made when the Curador and the Auditor were set up here.
watch(
  () => (isAdmin.value ? movedSetupOf(route.query) : null),
  moved => {
    if (moved) {
      router.replace(accountScopedRoute(moved.name, {}, moved.query));
    }
  },
  { immediate: true }
);

onMounted(load);
</script>

<template>
  <AiTeamPageLayout :intro="t('CRM_AI_TEAM.SETTINGS.DESCRIPTION')">
    <p class="m-0 text-sm text-n-slate-11">
      {{ t('CRM_AI_TEAM.SETTINGS.COST') }}
    </p>
    <p
      v-if="!isLoading && !aiReady"
      class="m-0 p-3 text-sm rounded-lg bg-n-amber-2 text-n-amber-11"
    >
      {{ t('CRM_AI_TEAM.AI_NOT_READY') }}
    </p>
    <div v-if="isLoading" class="flex justify-center py-10"><Spinner /></div>
    <div v-else-if="hasError" class="flex flex-col items-start gap-2">
      <p class="m-0 text-sm text-n-ruby-11">
        {{ t('CRM_AI_TEAM.LOAD_ERROR') }}
      </p>
      <Button
        size="sm"
        variant="faded"
        color="slate"
        :label="t('CRM_AI_TEAM.RETRY')"
        @click="load"
      />
    </div>
    <template v-else>
      <section
        v-for="group in groups"
        :key="group.key"
        class="flex flex-col min-w-0 gap-2"
        :data-testid="`ai-team-group-${group.key.toLowerCase()}`"
      >
        <h2 class="m-0 text-sm font-medium break-words text-n-slate-11">
          {{ groupName(group.key) }}
        </h2>
        <ul class="grid gap-3 p-0 m-0 list-none md:grid-cols-2">
          <li
            v-for="agent in group.agents"
            :key="agent.kind"
            class="flex flex-col min-w-0 gap-3 p-4 rounded-xl outline outline-1 outline-n-weak bg-n-solid-1"
            :data-testid="`ai-team-agent-${agent.kind}`"
          >
            <div class="flex items-start justify-between min-w-0 gap-3">
              <div class="flex flex-col min-w-0 gap-1">
                <h3
                  class="flex flex-wrap items-center gap-2 m-0 text-sm font-medium break-words text-n-slate-12"
                >
                  {{ nameOf(agent.kind) }}
                  <span
                    v-if="!agent.available"
                    class="px-1.5 py-0.5 text-xs font-normal rounded bg-n-alpha-2 text-n-slate-11"
                  >
                    {{ t('CRM_AI_TEAM.SETTINGS.COMING_SOON') }}
                  </span>
                </h3>
                <p class="m-0 text-sm break-words text-n-slate-11">
                  {{ descriptionOf(agent.kind) }}
                </p>
              </div>
              <Switch
                v-if="agent.available && !isLocked(agent)"
                :model-value="agent.enabled"
                :disabled="saving === agent.kind"
                :aria-label="
                  t('CRM_AI_TEAM.SETTINGS.SWITCH', { name: nameOf(agent.kind) })
                "
                class="mt-0.5"
                @update:model-value="toggle(agent)"
              />
            </div>
            <template v-if="agent.available">
              <ul
                class="flex flex-wrap min-w-0 gap-2 p-0 m-0 list-none"
                :data-testid="`ai-team-summary-${agent.kind}`"
              >
                <li
                  class="px-2 py-0.5 text-xs break-words rounded-md bg-n-alpha-2 text-n-slate-12"
                  :data-testid="`ai-team-autonomy-${agent.kind}`"
                >
                  {{ autonomySummary(agent) }}
                </li>
                <li
                  class="px-2 py-0.5 text-xs break-words rounded-md bg-n-alpha-2 text-n-slate-11"
                  :data-testid="`ai-team-instructions-summary-${agent.kind}`"
                >
                  {{ instructionsSummary(agent) }}
                </li>
              </ul>
              <p
                v-if="isLocked(agent)"
                class="m-0 text-xs break-words text-n-slate-11"
                :data-testid="`ai-team-locked-${agent.kind}`"
              >
                {{ t('CRM_AI_TEAM.SETTINGS.ADMINS_ONLY') }}
              </p>
              <div v-else class="flex flex-wrap min-w-0 gap-2">
                <Button
                  size="sm"
                  variant="faded"
                  color="slate"
                  type="button"
                  class="max-w-full"
                  icon="i-lucide-sliders-horizontal"
                  :data-testid="`ai-team-open-${agent.kind}`"
                  :label="
                    canEdit(agent)
                      ? t('CRM_AI_TEAM.SETTINGS.DETAILS_EDIT')
                      : t('CRM_AI_TEAM.SETTINGS.DETAILS')
                  "
                  @click="openAgent(agent)"
                />
              </div>
            </template>
          </li>
          <AiTeamRelationshipCard
            v-if="group.key === 'SERVICE' && hasSocialInbox"
          />
        </ul>
      </section>
      <div
        class="flex flex-col min-w-0 gap-2 text-sm text-n-slate-11"
        data-testid="ai-team-moved"
      >
        <p class="m-0 break-words">
          {{ t('CRM_AI_TEAM.SETTINGS.MOVED_BRAIN') }}
          <router-link
            :to="accountScopedRoute(BRAIN_ROUTE)"
            class="text-n-blue-11 hover:underline"
            data-testid="ai-team-moved-brain"
          >
            {{ t('CRM_AI_TEAM.SETTINGS.MOVED_BRAIN_LINK') }}
          </router-link>
        </p>
        <p v-if="isAdmin" class="m-0 break-words">
          {{ t('CRM_AI_TEAM.SETTINGS.MOVED_EVALUATE') }}
          <router-link
            :to="accountScopedRoute(RATINGS_ROUTE)"
            class="text-n-blue-11 hover:underline"
            data-testid="ai-team-moved-evaluate"
          >
            {{ t('CRM_AI_TEAM.SETTINGS.MOVED_EVALUATE_LINK') }}
          </router-link>
        </p>
      </div>
    </template>
    <AiTeamAgentDialog ref="dialog" :agent="currentAgent" @saved="replace" />
  </AiTeamPageLayout>
</template>
