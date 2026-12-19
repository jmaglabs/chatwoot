<script setup>
import { nextTick, onMounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { useMapGetter } from 'dashboard/composables/store';
import CrmAiAgentsAPI from 'dashboard/api/crmAiAgents';
import CrmKnowledgeFilesAPI from 'dashboard/api/crmKnowledgeFiles';
import CrmKnowledgeItemsAPI from 'dashboard/api/crmKnowledgeItems';
import Button from 'dashboard/components-next/button/Button.vue';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import { providerName } from '../../../settings/crmAi/helpers';
import { apiErrorMessage, formatDate } from '../helpers';

// What was published in this agent, by whom, and the way back to an old
// version. Restoring publishes it as a new version, so nothing is lost.
const props = defineProps({
  agentId: { type: [Number, String], required: true },
  // There is something on the form that was not saved.
  hasChanges: { type: Boolean, default: false },
});
const emit = defineEmits(['restored']);

const { t, locale } = useI18n();
const teams = useMapGetter('teams/getTeams');
const people = useMapGetter('agents/getAgents');

const versions = ref([]);
const agents = ref([]);
// null: the list could not be loaded.
const articles = ref(null);
const files = ref(null);
const isLoading = ref(true);
const hasError = ref(false);
const busyId = ref(null);
const confirmingId = ref(null);
const errorMessage = ref('');
const openVersion = ref(null);
const dialogRef = ref(null);

const SOURCES = {
  initial: () => t('CRM_AI_AGENTS.VERSIONS.SOURCES.INITIAL'),
  created: () => t('CRM_AI_AGENTS.VERSIONS.SOURCES.CREATED'),
  published: () => t('CRM_AI_AGENTS.VERSIONS.SOURCES.PUBLISHED'),
  edited: () => t('CRM_AI_AGENTS.VERSIONS.SOURCES.EDITED'),
  restored: () => t('CRM_AI_AGENTS.VERSIONS.SOURCES.RESTORED'),
  suggestion: () => t('CRM_AI_AGENTS.VERSIONS.SOURCES.SUGGESTION'),
};

// Same order and same names as the form.
const FIELDS = {
  name: () => t('CRM_AI_AGENTS.FORM.NAME'),
  role: () => t('CRM_AI_AGENTS.FORM.ROLE'),
  routing_description: () => t('CRM_AI_AGENTS.FORM.ROUTING_DESCRIPTION'),
  provider: () => t('CRM_AI.CHOICE.PROVIDER'),
  model: () => t('CRM_AI.CHOICE.MODEL'),
  instructions: () => t('CRM_AI_AGENTS.FORM.INSTRUCTIONS'),
  knowledge_scope: () => t('CRM_AI_AGENTS.FORM.KNOWLEDGE'),
  knowledge_item_ids: () => t('CRM_AI_AGENTS.VERSIONS.ARTICLES'),
  knowledge_file_ids: () => t('CRM_AI_AGENTS.VERSIONS.FILES'),
  knowledge: () => t('CRM_AI_AGENTS.VERSIONS.OLD_KNOWLEDGE'),
  route_agent_ids: () => t('CRM_AI_AGENTS.FORM.ROUTES'),
  capabilities: () => t('CRM_AI_AGENTS.FORM.CAPABILITIES'),
  handoff_team_id: () => t('CRM_AI_AGENTS.FORM.HANDOFF_TEAM'),
  handoff_assignee_id: () => t('CRM_AI_AGENTS.FORM.HANDOFF_ASSIGNEE'),
  handoff_message: () => t('CRM_AI_AGENTS.FORM.HANDOFF_MESSAGE'),
  max_replies_per_conversation: () => t('CRM_AI_AGENTS.FORM.REPLY_LIMIT'),
};
const fieldNames = fields =>
  (fields || []).map(field => FIELDS[field]?.() || field).join(', ');

const CAPABILITY_LABELS = {
  handoff: () => t('CRM_AI_AGENTS.CAPABILITIES.HANDOFF'),
  move_card: () => t('CRM_AI_AGENTS.CAPABILITIES.MOVE_CARD'),
  open_case: () => t('CRM_AI_AGENTS.CAPABILITIES.OPEN_CASE'),
  schedule_followup: () => t('CRM_AI_AGENTS.CAPABILITIES.SCHEDULE_FOLLOWUP'),
};

// What a version names may be gone since then.
const nameIn = (list, id) =>
  (list || []).find(item => item.id === id)?.name ||
  t('CRM_AI_AGENTS.VERSIONS.GONE');

const namesIn = (list, ids) =>
  ids?.map(id => (list ? nameIn(list, id) : `#${id}`)).join(', ');

const VALUES = {
  role: value =>
    value === 'triage'
      ? t('CRM_AI_AGENTS.ROLES.TRIAGE')
      : t('CRM_AI_AGENTS.ROLES.SPECIALIST'),
  provider: value => providerName(value),
  knowledge_scope: value =>
    value === 'selected'
      ? t('CRM_AI_AGENTS.KNOWLEDGE.SELECTED')
      : t('CRM_AI_AGENTS.KNOWLEDGE.ALL'),
  knowledge_item_ids: ids => namesIn(articles.value, ids),
  knowledge_file_ids: ids => namesIn(files.value, ids),
  route_agent_ids: ids => ids?.map(id => nameIn(agents.value, id)).join(', '),
  capabilities: items =>
    items?.map(item => CAPABILITY_LABELS[item]?.() || item).join(', '),
  handoff_team_id: id => id && nameIn(teams.value, id),
  handoff_assignee_id: id => id && nameIn(people.value, id),
};
// The lists only matter when the agent does not read the whole base, and the
// old text only when the version still has one.
const isShown = (field, config) => {
  if (field === 'knowledge') return Boolean(config.knowledge);
  if (field === 'knowledge_item_ids' || field === 'knowledge_file_ids') {
    return config.knowledge_scope === 'selected';
  }
  return true;
};
const shownFields = config =>
  Object.keys(FIELDS).filter(field => isShown(field, config));
const valueText = (field, config) => {
  const value = config[field];
  return (
    (VALUES[field] ? VALUES[field](value) : value) ||
    t('CRM_AI_AGENTS.VERSIONS.BLANK')
  );
};

const byline = version =>
  [formatDate(version.created_at, locale.value), version.user_name]
    .filter(Boolean)
    .join(' · ');

// Only for the names: without them the versions still open.
const loadKnowledge = async () => {
  const [items, uploads] = await Promise.allSettled([
    CrmKnowledgeItemsAPI.get(),
    CrmKnowledgeFilesAPI.get(),
  ]);
  articles.value =
    items.value?.data.payload?.map(({ id, title }) => ({ id, name: title })) ||
    null;
  files.value = uploads.value?.data.payload || null;
};

const load = async () => {
  isLoading.value = true;
  hasError.value = false;
  try {
    const [{ data }, list] = await Promise.all([
      CrmAiAgentsAPI.getVersions(props.agentId),
      CrmAiAgentsAPI.get(),
    ]);
    versions.value = data.payload || [];
    agents.value = list.data.payload || [];
  } catch (error) {
    hasError.value = true;
  } finally {
    isLoading.value = false;
  }
};

const run = async (version, action) => {
  busyId.value = version.id;
  errorMessage.value = '';
  try {
    await action();
  } catch (error) {
    errorMessage.value = apiErrorMessage(
      error,
      t('CRM_AI_AGENTS.GENERIC_ERROR')
    );
  } finally {
    busyId.value = null;
  }
};

const view = version =>
  run(version, async () => {
    const { data } = await CrmAiAgentsAPI.getVersion(props.agentId, version.id);
    openVersion.value = data.payload;
    await nextTick();
    dialogRef.value.open();
  });

const restore = version =>
  run(version, async () => {
    const { data } = await CrmAiAgentsAPI.restoreVersion(
      props.agentId,
      version.id
    );
    confirmingId.value = null;
    useAlert(
      data.missing_fields?.length
        ? t('CRM_AI_AGENTS.VERSIONS.RESTORED_PARTLY', {
            number: version.number,
            fields: fieldNames(data.missing_fields),
          })
        : t('CRM_AI_AGENTS.VERSIONS.RESTORED', { number: version.number })
    );
    emit('restored');
  });

onMounted(() => {
  load();
  loadKnowledge();
});
</script>

<template>
  <section data-testid="ai-agent-versions" class="flex flex-col gap-3">
    <p class="mb-0 text-sm text-n-slate-11">
      {{ t('CRM_AI_AGENTS.VERSIONS.DESCRIPTION') }}
    </p>
    <div v-if="isLoading" class="flex justify-center py-10">
      <Spinner />
    </div>
    <div v-else-if="hasError" class="flex flex-wrap items-center gap-3">
      <p role="alert" class="mb-0 text-sm text-n-ruby-11">
        {{ t('CRM_AI_AGENTS.VERSIONS.LOAD_ERROR') }}
      </p>
      <Button
        :label="t('CRM_AI_AGENTS.RETRY')"
        variant="faded"
        size="sm"
        type="button"
        @click="load"
      />
    </div>
    <p
      v-else-if="!versions.length"
      data-testid="ai-agent-versions-empty"
      class="py-6 mb-0 text-sm text-center text-n-slate-11"
    >
      {{ t('CRM_AI_AGENTS.VERSIONS.EMPTY') }}
    </p>
    <ul
      v-else
      class="flex flex-col m-0 list-none border divide-y rounded-xl border-n-weak divide-n-weak"
    >
      <li
        v-for="version in versions"
        :key="version.id"
        data-testid="ai-agent-version-row"
        class="flex flex-col gap-2 px-4 py-3"
      >
        <div class="flex flex-wrap items-center gap-x-3 gap-y-1">
          <span class="text-sm font-medium text-n-slate-12">
            {{ t('CRM_AI_AGENTS.STATUS.VERSION', { number: version.number }) }}
          </span>
          <span
            v-if="version.current"
            data-testid="ai-agent-version-current"
            class="px-2 py-0.5 text-xs rounded-full bg-n-teal-3 text-n-teal-11"
          >
            {{ t('CRM_AI_AGENTS.VERSIONS.CURRENT') }}
          </span>
          <span class="text-xs text-n-slate-11">
            {{ SOURCES[version.source]?.() || version.source }}
          </span>
        </div>
        <span class="text-xs break-words text-n-slate-11">
          {{ byline(version) }}
        </span>
        <p
          v-if="version.changed_fields?.length"
          data-testid="ai-agent-version-changes"
          class="mb-0 text-sm break-words text-n-slate-12"
        >
          {{
            t('CRM_AI_AGENTS.VERSIONS.CHANGED', {
              fields: fieldNames(version.changed_fields),
            })
          }}
        </p>
        <div
          v-if="confirmingId === version.id"
          class="flex flex-col items-start gap-2"
        >
          <p class="mb-0 text-sm text-n-slate-12">
            {{
              t('CRM_AI_AGENTS.VERSIONS.CONFIRM', { number: version.number })
            }}
            <span
              v-if="hasChanges"
              data-testid="ai-agent-version-unsaved"
              class="text-n-ruby-11"
            >
              {{ t('CRM_AI_AGENTS.VERSIONS.CONFIRM_UNSAVED') }}
            </span>
          </p>
          <div class="flex flex-wrap gap-2">
            <Button
              data-testid="ai-agent-version-confirm"
              :label="t('CRM_AI_AGENTS.VERSIONS.RESTORE')"
              size="sm"
              type="button"
              :is-loading="busyId === version.id"
              :disabled="Boolean(busyId)"
              @click="restore(version)"
            />
            <Button
              :label="t('CRM_AI_AGENTS.CANCEL')"
              variant="faded"
              color="slate"
              size="sm"
              type="button"
              @click="confirmingId = null"
            />
          </div>
        </div>
        <div v-else class="flex flex-wrap gap-2">
          <Button
            data-testid="ai-agent-version-view"
            :label="t('CRM_AI_AGENTS.VERSIONS.VIEW')"
            variant="faded"
            color="slate"
            size="sm"
            type="button"
            :disabled="Boolean(busyId)"
            @click="view(version)"
          />
          <Button
            v-if="!version.current"
            data-testid="ai-agent-version-restore"
            :label="t('CRM_AI_AGENTS.VERSIONS.RESTORE')"
            variant="faded"
            size="sm"
            type="button"
            :disabled="Boolean(busyId)"
            @click="confirmingId = version.id"
          />
        </div>
      </li>
    </ul>
    <p
      v-if="errorMessage"
      role="alert"
      data-testid="ai-agent-versions-error"
      class="mb-0 text-sm break-words text-n-ruby-11"
    >
      {{ errorMessage }}
    </p>

    <Dialog
      v-if="openVersion"
      ref="dialogRef"
      width="2xl"
      :title="t('CRM_AI_AGENTS.STATUS.VERSION', { number: openVersion.number })"
      :description="byline(openVersion)"
      :show-confirm-button="false"
      :cancel-button-label="t('CRM_AI_AGENTS.VERSIONS.CLOSE')"
    >
      <dl
        data-testid="ai-agent-version-config"
        class="flex flex-col gap-4 m-0 overflow-y-auto max-h-[60vh]"
      >
        <div
          v-for="field in shownFields(openVersion.config)"
          :key="field"
          class="flex flex-col min-w-0 gap-1"
        >
          <dt class="text-xs font-medium text-n-slate-11">
            {{ FIELDS[field]() }}
          </dt>
          <dd
            class="m-0 text-sm whitespace-pre-wrap break-words text-n-slate-12"
          >
            {{ valueText(field, openVersion.config) }}
          </dd>
        </div>
      </dl>
    </Dialog>
  </section>
</template>
