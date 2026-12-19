<script setup>
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute, useRouter } from 'vue-router';
import { useAlert } from 'dashboard/composables';
import { useAccount } from 'dashboard/composables/useAccount';
import CrmAiAgentsAPI from 'dashboard/api/crmAiAgents';
import Button from 'dashboard/components-next/button/Button.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import TabBar from 'dashboard/components-next/tabbar/TabBar.vue';
import AiAgentConfigFields from '../components/AiAgentConfigFields.vue';
import AiAgentDraftChanges from '../components/AiAgentDraftChanges.vue';
import AiAgentInboxes from '../components/AiAgentInboxes.vue';
import AiAgentStatus from '../components/AiAgentStatus.vue';
import AiAgentTest from '../components/AiAgentTest.vue';
import AiAgentVersions from '../components/AiAgentVersions.vue';
import AiSetupWarning from '../components/AiSetupWarning.vue';
import CrmPageLayout from '../../components/CrmPageLayout.vue';
import {
  ROUTES,
  apiErrorMessage,
  buildConfig,
  buildPayload,
  emptyAgent,
  formFromAgent,
  formToEdit,
  formatDate,
  lacksKnowledge,
  providerChoiceProblem,
  toggledIds,
  validReplyLimit,
} from '../helpers';

// Create one AI agent, or edit it: the configuration goes through draft and
// publish, can be tested without sending anything, and keeps its versions.
// The on/off switch and the inboxes change right away.
const { t, locale } = useI18n();
const route = useRoute();
const router = useRouter();
const { accountScopedRoute } = useAccount();

const agentId = computed(() => route.params.agentId);
const isEditing = computed(() => Boolean(agentId.value));

const agent = ref(null);
const form = ref(emptyAgent());
const savedConfig = ref('');
const aiSettings = ref(null);
const isLoading = ref(false);
const hasError = ref(false);
const errorMessage = ref('');
// Name of the action in progress: save, publish, discard, enabled or inboxes.
const busy = ref('');
const isDiscarding = ref(false);
const inboxRevision = ref(0);
const activeTab = ref(0);

const configText = () => JSON.stringify(buildConfig(form.value));
const hasChanges = computed(
  () => isEditing.value && configText() !== savedConfig.value
);
const draft = computed(() => agent.value?.draft);
// A draft is of a person, of an external AI (by MCP) or of nobody known.
const draftInfo = computed(() => {
  const date = formatDate(draft.value.saved_at, locale.value);
  const { saved_by: person, saved_by_mcp: access } = draft.value;
  if (access) return t('CRM_AI_AGENTS.MCP.DRAFT_INFO', { name: access, date });
  return person
    ? t('CRM_AI_AGENTS.DRAFT.INFO_BY', { name: person, date })
    : t('CRM_AI_AGENTS.DRAFT.INFO', { date });
});

const tabs = computed(() => [
  { label: t('CRM_AI_AGENTS.TABS.CONFIG') },
  { label: t('CRM_AI_AGENTS.TABS.TEST') },
  { label: t('CRM_AI_AGENTS.TABS.VERSIONS') },
]);
const selectTab = tab => {
  activeTab.value = tabs.value.findIndex(item => item.label === tab.label);
};

// Shows the agent and puts its draft, or what is published, on the form.
const open = payload => {
  agent.value = payload;
  form.value = formToEdit(payload);
  savedConfig.value = configText();
};

const load = async () => {
  if (!isEditing.value) return;
  isLoading.value = true;
  hasError.value = false;
  try {
    const { data } = await CrmAiAgentsAPI.show(agentId.value);
    open(data.payload);
  } catch (error) {
    hasError.value = true;
  } finally {
    isLoading.value = false;
  }
};

const CHOICE_ERRORS = {
  NO_KEY: () => t('CRM_AI_AGENTS.SETUP.NO_KEY'),
  PROVIDER: () => t('CRM_AI_AGENTS.FORM.PROVIDER_REQUIRED'),
  MODEL: () => t('CRM_AI_AGENTS.FORM.MODEL_REQUIRED'),
};

const validate = () => {
  if (!form.value.name.trim()) return t('CRM_AI_AGENTS.FORM.NAME_REQUIRED');
  // agent.value holds the published provider and model, not the draft ones.
  const choice = providerChoiceProblem(
    form.value,
    agent.value && formFromAgent(agent.value),
    aiSettings.value
  );
  if (choice) return CHOICE_ERRORS[choice]();
  if (lacksKnowledge(form.value)) {
    return t('CRM_AI_AGENTS.KNOWLEDGE.REQUIRED');
  }
  if (!validReplyLimit(form.value.max_replies_per_conversation)) {
    return t('CRM_AI_AGENTS.FORM.REPLY_LIMIT_INVALID');
  }
  return '';
};

// Runs one action; a refusal shows the reason of the server.
const run = async (name, action) => {
  busy.value = name;
  errorMessage.value = '';
  try {
    await action();
    return true;
  } catch (error) {
    errorMessage.value = apiErrorMessage(
      error,
      t('CRM_AI_AGENTS.GENERIC_ERROR')
    );
    return false;
  } finally {
    busy.value = '';
  }
};

const create = () =>
  run('save', async () => {
    // Born off: nobody gets an answer from an agent that was never tested.
    const { data } = await CrmAiAgentsAPI.create({
      ...buildPayload(form.value),
      enabled: false,
    });
    useAlert(t('CRM_AI_AGENTS.FORM.CREATED'));
    router.replace(
      accountScopedRoute(ROUTES.EDIT, { agentId: data.payload.id })
    );
  });

const saveDraft = () =>
  run('save', async () => {
    const { data } = await CrmAiAgentsAPI.saveDraft(
      agentId.value,
      buildConfig(form.value)
    );
    open(data.payload);
    useAlert(t('CRM_AI_AGENTS.DRAFT.SAVED'));
  });

const publish = () =>
  run('publish', async () => {
    const { data } = await CrmAiAgentsAPI.publish(
      agentId.value,
      buildConfig(form.value)
    );
    open(data.payload);
    useAlert(t('CRM_AI_AGENTS.DRAFT.PUBLISHED'));
  });

const discard = () =>
  run('discard', async () => {
    const { data } = await CrmAiAgentsAPI.discardDraft(agentId.value);
    open(data.payload);
    isDiscarding.value = false;
    useAlert(t('CRM_AI_AGENTS.DRAFT.DISCARDED'));
  });

const submit = (action = isEditing.value ? publish : create) => {
  errorMessage.value = validate();
  if (!errorMessage.value) action();
};

// The switch and the inboxes are saved alone and leave the form as it is.
const updateNow = (name, attributes, message) =>
  run(name, async () => {
    const { data } = await CrmAiAgentsAPI.update(agentId.value, attributes);
    agent.value = data.payload;
    form.value.inbox_ids = [...(data.payload.inbox_ids || [])];
    useAlert(message);
  });

const toggleEnabled = enabled =>
  updateNow(
    'enabled',
    { enabled },
    enabled
      ? t('CRM_AI_AGENTS.STATUS.TURNED_ON')
      : t('CRM_AI_AGENTS.STATUS.TURNED_OFF')
  );

const toggleInbox = async (id, checked) => {
  const ids = toggledIds(form.value.inbox_ids, id, checked);
  if (!isEditing.value) {
    form.value.inbox_ids = ids;
    return;
  }
  const saved = await updateNow(
    'inboxes',
    { inbox_ids: ids },
    t('CRM_AI_AGENTS.FORM.INBOXES_SAVED')
  );
  if (!saved) inboxRevision.value += 1;
};

watch(
  agentId,
  () => {
    agent.value = null;
    form.value = formFromAgent({});
    errorMessage.value = '';
    isDiscarding.value = false;
    activeTab.value = 0;
    load();
  },
  { immediate: true }
);
</script>

<template>
  <CrmPageLayout
    :title="
      isEditing
        ? agent?.name || t('CRM_AI_AGENTS.FORM.EDIT_TITLE')
        : t('CRM_AI_AGENTS.FORM.NEW_TITLE')
    "
    :back-url="accountScopedRoute(ROUTES.INDEX)"
    :back-label="t('CRM_AI_AGENTS.TITLE')"
  >
    <AiSetupWarning skip-no-key @loaded="aiSettings = $event" />

    <div v-if="isLoading" class="flex justify-center py-10">
      <Spinner />
    </div>
    <p v-else-if="hasError" role="alert" class="mb-0 text-sm text-n-ruby-11">
      {{ t('CRM_AI_AGENTS.LOAD_ERROR') }}
    </p>
    <template v-else>
      <template v-if="agent">
        <AiAgentStatus
          :agent="agent"
          :has-changes="hasChanges"
          :disabled="Boolean(busy)"
          @toggle="toggleEnabled"
        />
        <p
          v-if="lacksKnowledge(agent)"
          role="status"
          data-testid="ai-agent-knowledge-lost"
          class="px-4 py-3 mb-0 text-sm break-words rounded-xl bg-n-amber-3 text-n-amber-12"
        >
          {{ t('CRM_AI_AGENTS.KNOWLEDGE.LOST') }}
        </p>
        <div class="max-w-full overflow-x-auto">
          <TabBar
            :tabs="tabs"
            :initial-active-tab="activeTab"
            @tab-changed="selectTab"
          />
        </div>
      </template>

      <form
        v-show="activeTab === 0"
        data-testid="ai-agent-form"
        class="flex flex-col gap-6"
        @submit.prevent="submit()"
      >
        <p
          v-if="draft"
          data-testid="ai-agent-draft-info"
          class="px-4 py-3 mb-0 text-sm break-words rounded-xl bg-n-amber-3 text-n-amber-12"
        >
          {{ draftInfo }}
          <span v-if="draft.outdated" data-testid="ai-agent-draft-outdated">
            {{ t('CRM_AI_AGENTS.DRAFT.OUTDATED') }}
          </span>
        </p>
        <AiAgentDraftChanges
          v-if="draft"
          :published="buildConfig(formFromAgent(agent))"
          :draft="buildConfig(form)"
        />
        <AiAgentInboxes
          v-if="isEditing"
          :ids="form.inbox_ids"
          :disabled="Boolean(busy)"
          :revision="inboxRevision"
          @toggle="toggleInbox"
        />
        <AiAgentConfigFields
          :key="agentId"
          v-model="form"
          :agent-id="agentId"
          :ai-settings="aiSettings"
        />
        <AiAgentInboxes
          v-if="!isEditing"
          :ids="form.inbox_ids"
          @toggle="toggleInbox"
        />

        <!-- Reaches the edge of the screen, past the padding of the page, and on
             phones leaves the corner to the floating menu button. -->
        <div
          class="sticky z-10 flex flex-col gap-2 py-3 -bottom-24 md:-bottom-8 ps-16 md:ps-0 border-t border-n-weak bg-n-surface-1"
        >
          <p
            v-if="errorMessage"
            role="alert"
            data-testid="ai-agent-error"
            class="mb-0 text-sm break-words text-n-ruby-11"
          >
            {{ errorMessage }}
          </p>
          <p v-if="!isEditing" class="mb-0 text-xs text-n-slate-11">
            {{ t('CRM_AI_AGENTS.FORM.CREATE_HELP') }}
          </p>
          <div v-if="isDiscarding" class="flex flex-wrap items-center gap-2">
            <span class="text-sm text-n-slate-12">
              {{ t('CRM_AI_AGENTS.DRAFT.CONFIRM_DISCARD') }}
            </span>
            <Button
              data-testid="ai-agent-confirm-discard"
              :label="t('CRM_AI_AGENTS.DRAFT.DISCARD')"
              color="ruby"
              size="sm"
              type="button"
              :is-loading="busy === 'discard'"
              :disabled="Boolean(busy)"
              @click="discard"
            />
            <Button
              :label="t('CRM_AI_AGENTS.CANCEL')"
              variant="faded"
              color="slate"
              size="sm"
              type="button"
              @click="isDiscarding = false"
            />
          </div>
          <div v-else-if="isEditing" class="flex flex-wrap gap-2">
            <Button
              data-testid="ai-agent-publish"
              :label="t('CRM_AI_AGENTS.DRAFT.PUBLISH')"
              type="submit"
              size="sm"
              :is-loading="busy === 'publish'"
              :disabled="Boolean(busy) || !(hasChanges || draft)"
            />
            <Button
              data-testid="ai-agent-save-draft"
              :label="t('CRM_AI_AGENTS.DRAFT.SAVE')"
              variant="faded"
              color="slate"
              type="button"
              size="sm"
              :is-loading="busy === 'save'"
              :disabled="Boolean(busy) || !hasChanges"
              @click="submit(saveDraft)"
            />
            <Button
              v-if="draft"
              data-testid="ai-agent-discard"
              :label="t('CRM_AI_AGENTS.DRAFT.DISCARD')"
              variant="ghost"
              color="ruby"
              type="button"
              size="sm"
              :disabled="Boolean(busy)"
              @click="isDiscarding = true"
            />
          </div>
          <div v-else class="flex flex-wrap gap-2">
            <Button
              data-testid="ai-agent-save"
              :label="t('CRM_AI_AGENTS.FORM.CREATE')"
              type="submit"
              size="sm"
              :is-loading="busy === 'save'"
              :disabled="Boolean(busy)"
            />
            <Button
              :label="t('CRM_AI_AGENTS.CANCEL')"
              variant="faded"
              color="slate"
              type="button"
              size="sm"
              @click="router.push(accountScopedRoute(ROUTES.INDEX))"
            />
          </div>
        </div>
      </form>

      <template v-if="agent">
        <p
          v-if="errorMessage && activeTab !== 0"
          role="alert"
          class="mb-0 text-sm break-words text-n-ruby-11"
        >
          {{ errorMessage }}
        </p>
        <AiAgentTest
          v-show="activeTab === 1"
          :key="agentId"
          :agent-id="agent.id"
          :config="buildConfig(form)"
          :is-published="!hasChanges && !draft"
        />
        <AiAgentVersions
          v-if="activeTab === 2"
          :agent-id="agent.id"
          :has-changes="hasChanges"
          @restored="load"
        />
      </template>
    </template>
  </CrmPageLayout>
</template>
