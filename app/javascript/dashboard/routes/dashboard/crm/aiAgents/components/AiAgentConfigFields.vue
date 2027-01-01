<script setup>
import { computed, onMounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useStore } from 'vuex';
import { useMapGetter } from 'dashboard/composables/store';
import CrmAiAgentsAPI from 'dashboard/api/crmAiAgents';
import Checkbox from 'dashboard/components-next/checkbox/Checkbox.vue';
import AiAgentFilters from './AiAgentFilters.vue';
import AiAgentKnowledge from './AiAgentKnowledge.vue';
import AiAgentMedia from './AiAgentMedia.vue';
import AiAgentMediaCreation from './AiAgentMediaCreation.vue';
import AiAgentVoiceReplies from './AiAgentVoiceReplies.vue';
import AiAgentSchedule from './AiAgentSchedule.vue';
import AiAgentTools from './AiAgentTools.vue';
import AiAgentWebSearch from './AiAgentWebSearch.vue';
import AiProviderModelFields from './AiProviderModelFields.vue';
import AiSetupNotice from './AiSetupNotice.vue';
import { choiceProviders, choiceReady } from '../../../settings/crmAi/helpers';
import {
  CAPABILITIES,
  FIXED_CAPABILITIES,
  LIMITS,
  MAX_CONSULT_AGENTS,
  setupProblem,
  toggledIds,
} from '../helpers';

// Fields of one AI agent that go through draft and versions: its provider and
// model, what it knows, which agents it may pass the conversation to or ask, what it
// can do and who takes over when it hands the conversation to a person.
const props = defineProps({
  agentId: { type: [Number, String], default: null },
  aiSettings: { type: Object, default: null },
});
const form = defineModel({ type: Object, required: true });

const { t } = useI18n();
const store = useStore();

const teams = useMapGetter('teams/getTeams');
const agents = useMapGetter('agents/getAgents');
const otherAgents = ref([]);
// Of the account: the hours of every agent follow it.
const timeZone = ref('');

const fieldClass =
  'w-full px-3 py-2 text-sm border rounded-lg bg-n-alpha-black2 border-n-weak text-n-slate-12 focus:outline-none focus:border-n-brand';

const providers = computed(() => choiceProviders(props.aiSettings));
const hasNoKey = computed(() => setupProblem(props.aiSettings) === 'NO_KEY');
const isProviderWithoutKey = computed(() =>
  Boolean(
    providers.value &&
      form.value.provider &&
      !choiceReady(providers.value, form.value.provider)
  )
);

const isRouteChecked = id => form.value.route_agent_ids.includes(id);
const toggleRoute = (id, checked) => {
  form.value.route_agent_ids = toggledIds(
    form.value.route_agent_ids,
    id,
    checked
  );
};

const isConsultChecked = id => form.value.consult_agent_ids.includes(id);
const isConsultFull = computed(
  () => form.value.consult_agent_ids.length >= MAX_CONSULT_AGENTS
);
const toggleConsult = (id, checked) => {
  form.value.consult_agent_ids = toggledIds(
    form.value.consult_agent_ids,
    id,
    checked
  );
};

// Every other agent of the account can receive the conversation or be asked.
const loadOtherAgents = async () => {
  try {
    const { data } = await CrmAiAgentsAPI.get();
    otherAgents.value = (data.payload || []).filter(
      item => String(item.id) !== String(props.agentId)
    );
    timeZone.value = data.meta?.time_zone || '';
  } catch (error) {
    otherAgents.value = [];
  }
};

const isFixedCapability = item => FIXED_CAPABILITIES.includes(item);
const isCapabilityChecked = item =>
  isFixedCapability(item) || form.value.capabilities.includes(item);
// A reminder is for the person the agent hands over to.
const lacksReminderPerson = item =>
  item === 'create_reminder' &&
  form.value.capabilities.includes(item) &&
  !form.value.handoff_assignee_id;
const toggleCapability = (item, checked) => {
  form.value.capabilities = toggledIds(form.value.capabilities, item, checked);
};

onMounted(() => {
  store.dispatch('teams/get');
  store.dispatch('agents/get');
  loadOtherAgents();
});
</script>

<template>
  <div class="flex flex-col gap-6">
    <section class="flex flex-col gap-4">
      <label class="flex flex-col gap-1 text-sm text-n-slate-12">
        {{ t('CRM_AI_AGENTS.FORM.NAME') }}
        <input
          v-model="form.name"
          data-testid="ai-agent-name"
          type="text"
          :maxlength="LIMITS.NAME"
          :placeholder="t('CRM_AI_AGENTS.FORM.NAME_PLACEHOLDER')"
          :class="fieldClass"
        />
      </label>
      <label class="flex flex-col gap-1 text-sm text-n-slate-12">
        {{ t('CRM_AI_AGENTS.FORM.ROUTING_DESCRIPTION') }}
        <span class="text-xs text-n-slate-11">
          {{ t('CRM_AI_AGENTS.FORM.ROUTING_DESCRIPTION_HELP') }}
        </span>
        <input
          v-model="form.routing_description"
          data-testid="ai-agent-routing-description"
          type="text"
          :maxlength="LIMITS.ROUTING_DESCRIPTION"
          :placeholder="t('CRM_AI_AGENTS.FORM.ROUTING_DESCRIPTION_PLACEHOLDER')"
          :class="fieldClass"
        />
      </label>
      <AiSetupNotice v-if="hasNoKey" problem="NO_KEY" />
      <template v-else>
        <AiProviderModelFields
          v-model:provider="form.provider"
          v-model:model="form.model"
          :providers="providers"
          :field-class="fieldClass"
        />
        <p
          v-if="isProviderWithoutKey"
          role="status"
          data-testid="ai-agent-provider-without-key"
          class="px-4 py-3 mb-0 text-sm break-words rounded-xl bg-n-amber-3 text-n-amber-12"
        >
          {{ t('CRM_AI_AGENTS.FORM.PROVIDER_WITHOUT_KEY') }}
        </p>
      </template>
    </section>

    <section class="flex flex-col gap-4">
      <label class="flex flex-col gap-1 text-sm text-n-slate-12">
        {{ t('CRM_AI_AGENTS.FORM.INSTRUCTIONS') }}
        <textarea
          v-model="form.instructions"
          data-testid="ai-agent-instructions"
          rows="6"
          :maxlength="LIMITS.INSTRUCTIONS"
          :placeholder="t('CRM_AI_AGENTS.FORM.INSTRUCTIONS_PLACEHOLDER')"
          :class="fieldClass"
        />
        <span
          data-testid="ai-agent-instructions-count"
          class="text-xs text-end text-n-slate-11"
        >
          {{ form.instructions.length }} / {{ LIMITS.INSTRUCTIONS }}
        </span>
      </label>
    </section>

    <AiAgentKnowledge v-model="form" :agent-id="agentId" />

    <AiAgentMedia v-model="form" :providers="providers" />

    <AiAgentVoiceReplies
      v-model="form"
      :ai-settings="aiSettings"
      :agent-id="agentId"
      :field-class="fieldClass"
    />

    <AiAgentMediaCreation
      v-model="form"
      :providers="providers"
      :field-class="fieldClass"
    />

    <AiAgentSchedule
      v-model="form"
      :time-zone="timeZone"
      :field-class="fieldClass"
    />

    <AiAgentFilters v-model="form" :field-class="fieldClass" />

    <section class="flex flex-col gap-2">
      <h2 class="mb-0 text-sm font-medium text-n-slate-12">
        {{ t('CRM_AI_AGENTS.FORM.ROUTES') }}
      </h2>
      <p class="mb-0 text-xs text-n-slate-11">
        {{ t('CRM_AI_AGENTS.FORM.ROUTES_HELP') }}
      </p>
      <p v-if="!otherAgents.length" class="mb-0 text-sm text-n-slate-11">
        {{ t('CRM_AI_AGENTS.FORM.NO_ROUTES') }}
      </p>
      <ul
        v-else
        class="flex flex-col m-0 list-none border divide-y rounded-xl border-n-weak divide-n-weak"
      >
        <li v-for="other in otherAgents" :key="other.id">
          <label
            data-testid="ai-agent-route"
            class="flex items-center gap-3 px-3 py-2 text-sm cursor-pointer text-n-slate-12"
          >
            <Checkbox
              :model-value="isRouteChecked(other.id)"
              @update:model-value="checked => toggleRoute(other.id, checked)"
            />
            <span class="flex flex-col min-w-0">
              <span class="break-words">
                {{ other.name }}
                <span
                  v-if="other.enabled === false"
                  data-testid="ai-agent-route-off"
                  class="text-xs text-n-slate-11"
                >
                  {{ t('CRM_AI_AGENTS.FORM.ROUTE_OFF') }}
                </span>
              </span>
              <span
                v-if="other.routing_description"
                class="text-xs break-words text-n-slate-11"
              >
                {{ other.routing_description }}
              </span>
            </span>
          </label>
        </li>
      </ul>
    </section>

    <section data-testid="ai-agent-consults" class="flex flex-col gap-2">
      <h2 class="mb-0 text-sm font-medium text-n-slate-12">
        {{ t('CRM_AI_AGENTS.FORM.CONSULT') }}
      </h2>
      <p class="mb-0 text-xs text-n-slate-11">
        {{ t('CRM_AI_AGENTS.FORM.CONSULT_HELP') }}
      </p>
      <p v-if="!otherAgents.length" class="mb-0 text-sm text-n-slate-11">
        {{ t('CRM_AI_AGENTS.FORM.NO_CONSULTS') }}
      </p>
      <ul
        v-else
        class="flex flex-col m-0 list-none border divide-y rounded-xl border-n-weak divide-n-weak"
      >
        <li v-for="other in otherAgents" :key="other.id">
          <label
            data-testid="ai-agent-consult"
            class="flex items-center gap-3 px-3 py-2 text-sm cursor-pointer text-n-slate-12"
          >
            <Checkbox
              class="shrink-0"
              :model-value="isConsultChecked(other.id)"
              :disabled="!isConsultChecked(other.id) && isConsultFull"
              @update:model-value="checked => toggleConsult(other.id, checked)"
            />
            <span class="flex flex-col min-w-0">
              <span class="break-words">
                {{ other.name }}
                <span
                  v-if="other.enabled === false"
                  class="text-xs text-n-slate-11"
                >
                  {{ t('CRM_AI_AGENTS.FORM.CONSULT_OFF') }}
                </span>
              </span>
              <span
                v-if="other.routing_description"
                class="text-xs break-words text-n-slate-11"
              >
                {{ other.routing_description }}
              </span>
            </span>
          </label>
        </li>
      </ul>
    </section>

    <section class="flex flex-col gap-2">
      <h2 class="mb-0 text-sm font-medium text-n-slate-12">
        {{ t('CRM_AI_AGENTS.FORM.CAPABILITIES') }}
      </h2>
      <p class="mb-0 text-xs text-n-slate-11">
        {{ t('CRM_AI_AGENTS.FORM.CAPABILITIES_HELP') }}
      </p>
      <ul
        class="flex flex-col m-0 list-none border divide-y rounded-xl border-n-weak divide-n-weak"
      >
        <li v-for="item in CAPABILITIES" :key="item">
          <label
            data-testid="ai-agent-capability"
            class="flex items-start gap-3 px-3 py-2 text-sm text-n-slate-12"
            :class="isFixedCapability(item) ? '' : 'cursor-pointer'"
          >
            <Checkbox
              class="mt-0.5 shrink-0"
              :model-value="isCapabilityChecked(item)"
              :disabled="isFixedCapability(item)"
              @update:model-value="checked => toggleCapability(item, checked)"
            />
            <span class="flex flex-col min-w-0">
              <span>{{
                t(`CRM_AI_AGENTS.CAPABILITIES.${item.toUpperCase()}`)
              }}</span>
              <span class="text-xs text-n-slate-11">
                {{ t(`CRM_AI_AGENTS.CAPABILITY_HELP.${item.toUpperCase()}`) }}
              </span>
            </span>
          </label>
          <div v-if="lacksReminderPerson(item)" class="px-3 pb-3">
            <p
              role="status"
              data-testid="ai-agent-reminder-no-person"
              class="px-3 py-2 mb-0 text-sm break-words rounded-lg bg-n-amber-3 text-n-amber-12"
            >
              {{ t('CRM_AI_AGENTS.FORM.REMINDER_NO_PERSON') }}
            </p>
          </div>
        </li>
      </ul>
    </section>

    <AiAgentTools v-model="form" :field-class="fieldClass" />

    <AiAgentWebSearch
      v-model="form"
      :ai-settings="aiSettings"
      :field-class="fieldClass"
    />

    <section class="flex flex-col gap-4">
      <div class="flex flex-col gap-1">
        <h2 class="mb-0 text-sm font-medium text-n-slate-12">
          {{ t('CRM_AI_AGENTS.FORM.HANDOFF_TITLE') }}
        </h2>
        <p class="mb-0 text-xs text-n-slate-11">
          {{ t('CRM_AI_AGENTS.FORM.HANDOFF_HELP') }}
        </p>
      </div>
      <div class="grid gap-4 sm:grid-cols-2">
        <label class="flex flex-col gap-1 text-sm text-n-slate-12">
          {{ t('CRM_AI_AGENTS.FORM.HANDOFF_TEAM') }}
          <select
            v-model="form.handoff_team_id"
            data-testid="ai-agent-team"
            class="ltr:pr-6 rtl:pl-6"
            :class="fieldClass"
          >
            <option :value="null">
              {{ t('CRM_AI_AGENTS.FORM.NONE') }}
            </option>
            <option v-for="team in teams" :key="team.id" :value="team.id">
              {{ team.name }}
            </option>
          </select>
        </label>
        <label class="flex flex-col gap-1 text-sm text-n-slate-12">
          {{ t('CRM_AI_AGENTS.FORM.HANDOFF_ASSIGNEE') }}
          <select
            v-model="form.handoff_assignee_id"
            data-testid="ai-agent-assignee"
            class="ltr:pr-6 rtl:pl-6"
            :class="fieldClass"
          >
            <option :value="null">
              {{ t('CRM_AI_AGENTS.FORM.NONE') }}
            </option>
            <option
              v-for="person in agents"
              :key="person.id"
              :value="person.id"
            >
              {{ person.name }}
            </option>
          </select>
        </label>
      </div>
      <label class="flex flex-col gap-1 text-sm text-n-slate-12">
        {{ t('CRM_AI_AGENTS.FORM.HANDOFF_MESSAGE') }}
        <textarea
          v-model="form.handoff_message"
          data-testid="ai-agent-handoff-message"
          rows="2"
          :maxlength="LIMITS.HANDOFF_MESSAGE"
          :placeholder="t('CRM_AI_AGENTS.FORM.HANDOFF_MESSAGE_PLACEHOLDER')"
          :class="fieldClass"
        />
        <span class="text-xs text-n-slate-11">
          {{ t('CRM_AI_AGENTS.FORM.HANDOFF_MESSAGE_HELP') }}
        </span>
      </label>
    </section>
  </div>
</template>
