<script setup>
import { computed, onMounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute, useRouter } from 'vue-router';
import { useStore } from 'vuex';
import { useAlert } from 'dashboard/composables';
import { useAccount } from 'dashboard/composables/useAccount';
import { useMapGetter } from 'dashboard/composables/store';
import CrmAiAgentsAPI from 'dashboard/api/crmAiAgents';
import Button from 'dashboard/components-next/button/Button.vue';
import Checkbox from 'dashboard/components-next/checkbox/Checkbox.vue';
import ChannelIcon from 'dashboard/components-next/icon/ChannelIcon.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import Switch from 'dashboard/components-next/switch/Switch.vue';
import AiSetupWarning from '../components/AiSetupWarning.vue';
import {
  ACTIVE_CAPABILITIES,
  CAPABILITIES,
  LIMITS,
  ROUTES,
  apiErrorMessage,
  buildPayload,
  channelName,
  emptyAgent,
  formFromAgent,
  validReplyLimit,
} from '../helpers';

// Create or edit one AI agent: what it knows, where it answers and who
// takes over when it hands the conversation to a person.
const { t } = useI18n();
const route = useRoute();
const router = useRouter();
const store = useStore();
const { accountScopedRoute } = useAccount();

const allInboxes = useMapGetter('inboxes/getInboxes');
const teams = useMapGetter('teams/getTeams');
const agents = useMapGetter('agents/getAgents');

const agentId = computed(() => route.params.agentId);
const isEditing = computed(() => Boolean(agentId.value));

const form = ref(emptyAgent());
const isLoading = ref(false);
const hasError = ref(false);
const isSaving = ref(false);
const errorMessage = ref('');

const inboxes = computed(() =>
  [...(allInboxes.value || [])].sort((first, second) =>
    (first.name || '').localeCompare(second.name || '', undefined, {
      sensitivity: 'base',
    })
  )
);

const fieldClass =
  'w-full px-3 py-2 text-sm border rounded-lg bg-n-alpha-black2 border-n-weak text-n-slate-12 focus:outline-none focus:border-n-brand';

const isInboxChecked = id => form.value.inbox_ids.includes(id);
const toggleInbox = (id, checked) => {
  form.value.inbox_ids = checked
    ? [...form.value.inbox_ids, id]
    : form.value.inbox_ids.filter(item => item !== id);
};

const isActiveCapability = item => ACTIVE_CAPABILITIES.includes(item);

const load = async () => {
  if (!isEditing.value) return;
  isLoading.value = true;
  hasError.value = false;
  try {
    const { data } = await CrmAiAgentsAPI.show(agentId.value);
    form.value = formFromAgent(data.payload);
  } catch (error) {
    hasError.value = true;
  } finally {
    isLoading.value = false;
  }
};

const validate = () => {
  if (!form.value.name.trim()) return t('CRM_AI_AGENTS.FORM.NAME_REQUIRED');
  if (!validReplyLimit(form.value.max_replies_per_conversation)) {
    return t('CRM_AI_AGENTS.FORM.REPLY_LIMIT_INVALID');
  }
  return '';
};

const save = async () => {
  errorMessage.value = validate();
  if (errorMessage.value) return;

  isSaving.value = true;
  const payload = buildPayload(form.value);
  try {
    if (isEditing.value) {
      await CrmAiAgentsAPI.update(agentId.value, payload);
    } else {
      await CrmAiAgentsAPI.create(payload);
    }
    useAlert(t('CRM_AI_AGENTS.FORM.SAVED'));
    router.push(accountScopedRoute(ROUTES.INDEX));
  } catch (error) {
    errorMessage.value = apiErrorMessage(
      error,
      t('CRM_AI_AGENTS.GENERIC_ERROR')
    );
  } finally {
    isSaving.value = false;
  }
};

onMounted(() => {
  store.dispatch('teams/get');
  store.dispatch('agents/get');
  load();
});
</script>

<template>
  <main class="flex flex-col flex-1 h-full min-w-0 overflow-y-auto">
    <div class="flex flex-col w-full max-w-3xl gap-6 px-6 py-5 mx-auto">
      <header class="flex flex-col gap-1">
        <router-link
          :to="accountScopedRoute(ROUTES.INDEX)"
          class="text-sm text-n-slate-11 hover:underline"
        >
          {{ t('CRM_AI_AGENTS.FORM.BACK') }}
        </router-link>
        <h1 class="mb-0 text-xl font-medium text-n-slate-12">
          {{
            isEditing
              ? t('CRM_AI_AGENTS.FORM.EDIT_TITLE')
              : t('CRM_AI_AGENTS.FORM.NEW_TITLE')
          }}
        </h1>
      </header>

      <AiSetupWarning />

      <div v-if="isLoading" class="flex justify-center py-10">
        <Spinner />
      </div>
      <p v-else-if="hasError" role="alert" class="mb-0 text-sm text-n-ruby-11">
        {{ t('CRM_AI_AGENTS.LOAD_ERROR') }}
      </p>
      <form
        v-else
        data-testid="ai-agent-form"
        class="flex flex-col gap-6"
        @submit.prevent="save"
      >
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
          <div class="flex items-center gap-3">
            <Switch v-model="form.enabled" data-testid="ai-agent-enabled" />
            <div class="flex flex-col">
              <span class="text-sm text-n-slate-12">
                {{ t('CRM_AI_AGENTS.FORM.ENABLED') }}
              </span>
              <span class="text-xs text-n-slate-11">
                {{ t('CRM_AI_AGENTS.FORM.ENABLED_HELP') }}
              </span>
            </div>
          </div>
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
          <label class="flex flex-col gap-1 text-sm text-n-slate-12">
            {{ t('CRM_AI_AGENTS.FORM.KNOWLEDGE') }}
            <span class="text-xs text-n-slate-11">
              {{ t('CRM_AI_AGENTS.FORM.KNOWLEDGE_HELP') }}
            </span>
            <textarea
              v-model="form.knowledge"
              data-testid="ai-agent-knowledge"
              rows="10"
              :maxlength="LIMITS.KNOWLEDGE"
              :class="fieldClass"
            />
            <span
              data-testid="ai-agent-knowledge-count"
              class="text-xs text-end text-n-slate-11"
            >
              {{ form.knowledge.length }} / {{ LIMITS.KNOWLEDGE }}
            </span>
          </label>
        </section>

        <section class="flex flex-col gap-2">
          <h2 class="mb-0 text-sm font-medium text-n-slate-12">
            {{ t('CRM_AI_AGENTS.FORM.INBOXES') }}
          </h2>
          <p class="mb-0 text-xs text-n-slate-11">
            {{ t('CRM_AI_AGENTS.FORM.INBOXES_HELP') }}
          </p>
          <p v-if="!inboxes.length" class="mb-0 text-sm text-n-slate-11">
            {{ t('CRM_AI_AGENTS.FORM.NO_INBOXES') }}
          </p>
          <ul
            v-else
            class="flex flex-col m-0 list-none border divide-y rounded-xl border-n-weak divide-n-weak"
          >
            <li v-for="inbox in inboxes" :key="inbox.id">
              <label
                data-testid="ai-agent-inbox"
                class="flex items-center gap-3 px-3 py-2 text-sm cursor-pointer text-n-slate-12"
              >
                <Checkbox
                  :model-value="isInboxChecked(inbox.id)"
                  @update:model-value="
                    checked => toggleInbox(inbox.id, checked)
                  "
                />
                <ChannelIcon :inbox="inbox" class="flex-shrink-0 size-4" />
                <span class="truncate">{{ inbox.name }}</span>
                <span class="text-xs ms-auto text-n-slate-11">
                  {{ channelName(inbox.channel_type) }}
                </span>
              </label>
            </li>
          </ul>
        </section>

        <section class="flex flex-col gap-2">
          <h2 class="mb-0 text-sm font-medium text-n-slate-12">
            {{ t('CRM_AI_AGENTS.FORM.CAPABILITIES') }}
          </h2>
          <ul class="flex flex-col gap-2 m-0 list-none">
            <li
              v-for="item in CAPABILITIES"
              :key="item"
              data-testid="ai-agent-capability"
              class="flex items-center gap-3 text-sm"
              :class="
                isActiveCapability(item) ? 'text-n-slate-12' : 'text-n-slate-10'
              "
            >
              <Checkbox :model-value="isActiveCapability(item)" disabled />
              <span>{{
                t(`CRM_AI_AGENTS.CAPABILITIES.${item.toUpperCase()}`)
              }}</span>
              <span
                v-if="!isActiveCapability(item)"
                class="px-2 py-0.5 text-xs rounded-full bg-n-slate-3 text-n-slate-11"
              >
                {{ t('CRM_AI_AGENTS.FORM.SOON') }}
              </span>
            </li>
          </ul>
        </section>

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
          </label>
          <label class="flex flex-col gap-1 text-sm text-n-slate-12 sm:w-1/2">
            {{ t('CRM_AI_AGENTS.FORM.REPLY_LIMIT') }}
            <input
              v-model="form.max_replies_per_conversation"
              data-testid="ai-agent-reply-limit"
              type="number"
              min="1"
              :max="LIMITS.MAX_REPLIES"
              :class="fieldClass"
            />
            <span class="text-xs text-n-slate-11">
              {{ t('CRM_AI_AGENTS.FORM.REPLY_LIMIT_HELP') }}
            </span>
          </label>
        </section>

        <p
          v-if="errorMessage"
          role="alert"
          data-testid="ai-agent-error"
          class="mb-0 text-sm text-n-ruby-11"
        >
          {{ errorMessage }}
        </p>
        <div class="flex gap-2">
          <Button
            data-testid="ai-agent-save"
            :label="t('CRM_AI_AGENTS.FORM.SAVE')"
            type="submit"
            :is-loading="isSaving"
            :disabled="isSaving"
          />
          <Button
            :label="t('CRM_AI_AGENTS.CANCEL')"
            variant="faded"
            color="slate"
            type="button"
            @click="router.push(accountScopedRoute(ROUTES.INDEX))"
          />
        </div>
      </form>
    </div>
  </main>
</template>
