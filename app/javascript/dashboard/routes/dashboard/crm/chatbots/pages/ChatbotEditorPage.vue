<script setup>
import { computed, onMounted, provide, reactive, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRouter } from 'vue-router';
import { useLocalStorage } from '@vueuse/core';
import { useAlert } from 'dashboard/composables';
import { useMapGetter, useStore } from 'dashboard/composables/store';
import { useAccount } from 'dashboard/composables/useAccount';
import CrmChatbotsAPI from 'dashboard/api/crmChatbots';
import CrmFollowupsAPI from 'dashboard/api/crmFollowups';
import CrmFunnelsAPI from 'dashboard/api/crmFunnels';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';
import { isAccountModuleOff } from 'dashboard/helper/accountModules';
import Button from 'dashboard/components-next/button/Button.vue';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import SidePanel from 'dashboard/components-next/side-panel/SidePanel.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import TextArea from 'dashboard/components-next/textarea/TextArea.vue';
import BlockCard from '../components/BlockCard.vue';
import BlockEditor from '../components/BlockEditor.vue';
import TestChat from '../components/TestChat.vue';
import TriggersCard from '../components/TriggersCard.vue';
import FlowCanvas from '../components/canvas/FlowCanvas.vue';
import { useChatbotEditor } from '../composables/useChatbotEditor';
import { cleanFlow } from '../helpers/flow';
import { START_NODE } from '../helpers/layout';
import {
  BLOCK_EXITS,
  BLOCK_ICONS,
  BLOCK_TYPES,
  LIMITS,
  ROUTES,
} from '../helpers/constants';
import { formatDateTime } from '../../funnels/helpers/time';
import { apiErrorMessage } from '../../funnels/composables/useFunnelBoard';

// Editor of one chatbot (administrators). The blocks show on a board, linked
// by lines from each exit to the next block, or as a numbered list (better on
// a phone). Changes are a draft until "Publish". The test runs the flow on
// screen and sends nothing.
const { t, locale } = useI18n();
const router = useRouter();
const store = useStore();
const { route, accountScopedRoute, currentAccount } = useAccount();
const editor = useChatbotEditor();
provide('chatbotEditor', editor);

const agents = useMapGetter('agents/getAgents');
const teams = useMapGetter('teams/getTeams');
const labels = useMapGetter('labels/getLabels');
const attributes = useMapGetter('attributes/getAttributes');
editor.lookups.agents = agents;
editor.lookups.teams = teams;
editor.lookups.labels = labels;
editor.lookups.attributes = attributes;

const chatbot = ref(null);
const form = reactive({ name: '', description: '' });
const savedSnapshot = ref('');
const isLoading = ref(true);
const hasError = ref(false);
const isMissing = ref(false);
const isSaving = ref(false);
const saveError = ref('');
const showAddMenu = ref(false);
const currentBlockId = ref(null);
const panelMode = ref(null);
const panelRef = ref(null);
const versions = ref([]);
const isLoadingVersions = ref(false);
const pendingVersion = ref(null);
const publishDialog = ref(null);
const discardDialog = ref(null);
const restoreDialog = ref(null);
// "canvas" (board) or "list"; the phone starts on the list.
const view = useLocalStorage(
  'crm-chatbot-editor-view',
  window.innerWidth >= 768 ? 'canvas' : 'list'
);
// On the board the form opens docked on the left: a block or the start.
const dockMode = ref(null);
const isTesting = ref(false);

const chatbotId = computed(() => Number(route.params.chatbotId) || null);
editor.chatbotId = chatbotId;

const snapshot = () =>
  JSON.stringify({ form: { ...form }, flow: editor.flow.value });
const hasChanges = computed(() => snapshot() !== savedSnapshot.value);
const flowChanged = () =>
  JSON.stringify(editor.flow.value) !==
  JSON.stringify(JSON.parse(savedSnapshot.value || '{}').flow);

const flowProblems = computed(() => editor.errors.value[''] || []);

const status = computed(() => {
  const published = chatbot.value?.published;
  if (!published) return t('CRM_CHATBOTS.STATUS.DRAFT');
  return t('CRM_CHATBOTS.STATUS.PUBLISHED', { number: published.number });
});

const fill = data => {
  chatbot.value = data;
  form.name = data.name || '';
  form.description = data.description || '';
  editor.load(data.flow);
  editor.problems.value = data.problems || [];
  savedSnapshot.value = snapshot();
};

// After a save the screen keeps what is typed; only the status changes.
const refresh = data => {
  chatbot.value = { ...chatbot.value, ...data };
  editor.problems.value = data.problems || [];
};

const load = async () => {
  isLoading.value = true;
  hasError.value = false;
  isMissing.value = false;
  saveError.value = '';
  try {
    const { data } = await CrmChatbotsAPI.show(chatbotId.value);
    fill(data.payload);
  } catch (error) {
    if (error?.response?.status === 404) isMissing.value = true;
    else hasError.value = true;
  } finally {
    isLoading.value = false;
  }
};

// Opened by a link, the account may still be loading: funnels wait for it.
const funnelsOn = computed(
  () =>
    Boolean(currentAccount.value?.id) &&
    !isAccountModuleOff(currentAccount.value, FEATURE_FLAGS.CRM_FUNNELS)
);

const loadFunnels = async on => {
  editor.lookups.funnelsOn.value = on;
  if (!on) return;
  try {
    const { data } = await CrmFunnelsAPI.get();
    editor.lookups.funnels.value = data.payload || [];
  } catch {
    // Without funnels the stage action has nothing to choose.
  }
};

const followupsOn = computed(
  () =>
    Boolean(currentAccount.value?.id) &&
    !isAccountModuleOff(currentAccount.value, FEATURE_FLAGS.CRM_FOLLOWUPS)
);

const loadFollowups = async on => {
  editor.lookups.followupsOn.value = on;
  if (!on) return;
  try {
    const { data } = await CrmFollowupsAPI.get();
    editor.lookups.followups.value = data.payload || [];
  } catch {
    // Without follow-ups the action has nothing to choose.
  }
};

const loadChatbots = async () => {
  try {
    const { data } = await CrmChatbotsAPI.get();
    editor.lookups.chatbots.value = (data.payload || []).filter(
      item => item.id !== chatbotId.value
    );
  } catch {
    // Without the list the "go to chatbot" block has nothing to choose.
  }
};

// Saves the name and the flow that changed. False when something failed.
const save = async () => {
  isSaving.value = true;
  saveError.value = '';
  try {
    const before = JSON.parse(savedSnapshot.value || '{}').form || {};
    if (form.name !== before.name || form.description !== before.description) {
      const { data } = await CrmChatbotsAPI.update(chatbotId.value, {
        name: form.name.trim(),
        description: form.description,
      });
      refresh(data.payload);
    }
    if (flowChanged()) {
      const { data } = await CrmChatbotsAPI.saveDraft(
        chatbotId.value,
        cleanFlow(editor.flow.value)
      );
      refresh(data.payload);
    }
    savedSnapshot.value = snapshot();
    return true;
  } catch (error) {
    saveError.value = apiErrorMessage(error, t('CRM_CHATBOTS.ERROR'));
    return false;
  } finally {
    isSaving.value = false;
  }
};

const onSave = async () => {
  if (await save()) useAlert(t('CRM_CHATBOTS.EDITOR.SAVED'));
};

const publish = async () => {
  publishDialog.value?.close();
  if (hasChanges.value && !(await save())) return;
  isSaving.value = true;
  try {
    const { data } = await CrmChatbotsAPI.publish(chatbotId.value);
    refresh(data.payload);
    useAlert(t('CRM_CHATBOTS.EDITOR.PUBLISHED'));
  } catch (error) {
    const body = error?.response?.data || {};
    if (body.problems?.length) {
      // Each problem shows on its own block; this only says why it stopped.
      editor.problems.value = body.problems;
      saveError.value = t('CRM_CHATBOTS.EDITOR.FIX_PROBLEMS');
    } else {
      saveError.value = body.message || t('CRM_CHATBOTS.ERROR');
    }
  } finally {
    isSaving.value = false;
  }
};

const discard = async () => {
  discardDialog.value?.close();
  isSaving.value = true;
  try {
    const { data } = await CrmChatbotsAPI.discardDraft(chatbotId.value);
    fill(data.payload);
    useAlert(t('CRM_CHATBOTS.EDITOR.DISCARDED'));
  } catch (error) {
    useAlert(apiErrorMessage(error, t('CRM_CHATBOTS.ERROR')));
  } finally {
    isSaving.value = false;
  }
};

// --- blocks ---
const addBlock = type => {
  const after = editor.selectedBlock.value;
  const block = editor.add(type, after?.id || null);
  // A card added under another one follows it when nothing did.
  if (
    after &&
    (BLOCK_EXITS[after.type] || []).includes('next') &&
    !after.next
  ) {
    editor.update(after.id, { next: block.id });
  }
  showAddMenu.value = false;
  panelMode.value = 'block';
  panelRef.value?.open();
};

const editBlock = id => {
  editor.selectedId.value = id;
  panelMode.value = 'block';
  panelRef.value?.open();
};

// --- board ---
const openId = computed(() => {
  if (dockMode.value === 'start') return START_NODE;
  if (dockMode.value === 'block') return editor.selectedId.value;
  return null;
});

const openOnBoard = id => {
  if (id === START_NODE) {
    dockMode.value = 'start';
    return;
  }
  editor.selectedId.value = id;
  dockMode.value = 'block';
};

const closeDock = () => {
  dockMode.value = null;
};

const deleteDocked = () => {
  const id = editor.selectedId.value;
  if (id) editor.remove(id);
  closeDock();
};

const dockTitle = computed(() =>
  dockMode.value === 'block'
    ? editor.blockName(editor.selectedId.value)
    : t('CRM_CHATBOTS.EDITOR.TITLE')
);

const setView = value => {
  view.value = value;
  closeDock();
  panelRef.value?.close();
};

// A block removed on the board closes its form.
watch(editor.selectedBlock, block => {
  if (!block && dockMode.value === 'block') closeDock();
});

const closePanel = () => panelRef.value?.close();
const onPanelClose = () => {
  panelMode.value = null;
};

const deleteSelected = () => {
  const id = editor.selectedId.value;
  if (id) editor.remove(id);
  closePanel();
};

const panelTitle = computed(() => {
  if (panelMode.value === 'versions') return t('CRM_CHATBOTS.VERSIONS.TITLE');
  const id = editor.selectedId.value;
  return id ? editor.blockName(id) : '';
});

// --- versions ---
const openVersions = async () => {
  panelMode.value = 'versions';
  panelRef.value?.open();
  isLoadingVersions.value = true;
  try {
    const { data } = await CrmChatbotsAPI.getVersions(chatbotId.value);
    versions.value = data.payload || [];
  } catch (error) {
    versions.value = [];
    useAlert(t('CRM_CHATBOTS.ERROR'));
  } finally {
    isLoadingVersions.value = false;
  }
};

const askRestore = version => {
  pendingVersion.value = version;
  restoreDialog.value?.open();
};

const restore = async () => {
  const version = pendingVersion.value;
  restoreDialog.value?.close();
  if (!version) return;
  try {
    const { data } = await CrmChatbotsAPI.restoreVersion(
      chatbotId.value,
      version.id
    );
    fill(data.payload);
    closePanel();
    useAlert(t('CRM_CHATBOTS.VERSIONS.RESTORED'));
  } catch (error) {
    useAlert(apiErrorMessage(error, t('CRM_CHATBOTS.ERROR')));
  }
};

const testFlow = () => cleanFlow(editor.flow.value);
const onTestProblems = problems => {
  editor.problems.value = problems;
};

const goToList = () => router.push(accountScopedRoute(ROUTES.INDEX));

onMounted(() => {
  store.dispatch('agents/get');
  store.dispatch('labels/get');
  store.dispatch('teams/get');
  store.dispatch('attributes/get');
  loadChatbots();
});

watch(chatbotId, load, { immediate: true });
watch(funnelsOn, loadFunnels, { immediate: true });
watch(followupsOn, loadFollowups, { immediate: true });
</script>

<template>
  <main class="flex flex-col flex-1 h-full min-w-0 overflow-hidden">
    <header
      class="flex flex-wrap items-center gap-3 px-6 py-3 border-b border-n-weak"
    >
      <Button
        :label="t('CRM_CHATBOTS.BACK')"
        icon="i-lucide-arrow-left"
        size="sm"
        color="slate"
        variant="ghost"
        type="button"
        @click="goToList"
      />
      <h1 class="min-w-0 mb-0 text-lg font-medium truncate text-n-slate-12">
        {{ chatbot?.name || t('CRM_CHATBOTS.EDITOR.TITLE') }}
      </h1>
      <span
        v-if="chatbot"
        class="px-2 py-0.5 text-xs rounded-full"
        :class="
          chatbot.published
            ? 'bg-n-teal-3 text-n-teal-11'
            : 'bg-n-alpha-2 text-n-slate-11'
        "
        data-test="chatbot-status"
      >
        {{ status }}
      </span>
      <span
        v-if="chatbot?.published && chatbot.has_draft"
        class="text-xs text-n-amber-11"
      >
        {{ t('CRM_CHATBOTS.STATUS.UNPUBLISHED_CHANGES') }}
      </span>
      <div v-if="chatbot" class="flex flex-wrap items-center gap-2 ms-auto">
        <span v-if="hasChanges" class="text-xs text-n-amber-11">
          {{ t('CRM_CHATBOTS.EDITOR.UNSAVED') }}
        </span>
        <div
          class="flex p-0.5 rounded-lg bg-n-alpha-2"
          role="group"
          data-test="editor-view"
        >
          <button
            v-for="option in [
              { value: 'canvas', icon: 'i-lucide-workflow' },
              { value: 'list', icon: 'i-lucide-list' },
            ]"
            :key="option.value"
            type="button"
            class="flex items-center gap-1 px-2 py-1 text-xs rounded-md"
            :class="
              view === option.value
                ? 'bg-n-solid-1 text-n-slate-12 shadow-sm'
                : 'text-n-slate-11 hover:text-n-slate-12'
            "
            :aria-pressed="view === option.value"
            :data-test="`view-${option.value}`"
            @click="setView(option.value)"
          >
            <Icon :icon="option.icon" class="size-3.5" />
            {{ t(`CRM_CHATBOTS.CANVAS.VIEW.${option.value}`) }}
          </button>
        </div>
        <Button
          :label="t('CRM_CHATBOTS.VERSIONS.TITLE')"
          icon="i-lucide-history"
          size="sm"
          color="slate"
          variant="ghost"
          type="button"
          data-test="open-versions"
          @click="openVersions"
        />
        <Button
          v-if="chatbot.published && chatbot.has_draft"
          :label="t('CRM_CHATBOTS.EDITOR.DISCARD')"
          icon="i-lucide-undo-2"
          size="sm"
          color="slate"
          variant="ghost"
          type="button"
          :disabled="isSaving"
          data-test="discard-draft"
          @click="discardDialog?.open()"
        />
        <Button
          :label="t('CRM_CHATBOTS.EDITOR.SAVE')"
          icon="i-lucide-save"
          size="sm"
          color="slate"
          variant="faded"
          type="button"
          :is-loading="isSaving"
          :disabled="isSaving || !hasChanges"
          data-test="save-draft"
          @click="onSave"
        />
        <Button
          :label="t('CRM_CHATBOTS.EDITOR.PUBLISH')"
          icon="i-lucide-rocket"
          size="sm"
          type="button"
          :disabled="isSaving"
          data-test="publish"
          @click="publishDialog?.open()"
        />
      </div>
    </header>

    <div v-if="isLoading" class="flex justify-center py-10">
      <Spinner />
    </div>
    <div
      v-else-if="hasError"
      class="flex flex-col items-center gap-3 py-10 text-center"
    >
      <p role="alert" class="mb-0 text-sm text-n-ruby-11">
        {{ t('CRM_CHATBOTS.LOAD_ERROR') }}
      </p>
      <Button
        :label="t('CRM_CHATBOTS.RETRY')"
        size="sm"
        color="slate"
        variant="faded"
        type="button"
        @click="load"
      />
    </div>
    <p
      v-else-if="isMissing"
      class="py-10 mb-0 text-sm text-center text-n-slate-11"
    >
      {{ t('CRM_CHATBOTS.EDITOR.NOT_FOUND') }}
    </p>
    <div
      v-else-if="view === 'canvas'"
      class="flex flex-col flex-1 min-h-0"
      data-test="canvas-view"
    >
      <div
        v-if="saveError || flowProblems.length"
        role="alert"
        class="flex flex-col gap-1 px-4 py-2 text-sm border-b border-n-weak text-n-ruby-11"
      >
        <p v-if="saveError" class="mb-0" data-test="save-error">
          {{ saveError }}
        </p>
        <ul
          v-if="flowProblems.length"
          class="flex flex-col gap-1 m-0 list-none"
          data-test="flow-problems"
        >
          <li v-for="problem in flowProblems" :key="problem">
            {{ problem }}
          </li>
        </ul>
      </div>
      <div class="relative flex flex-1 min-h-0">
        <aside
          v-if="dockMode"
          class="flex flex-col flex-shrink-0 w-[24rem] max-w-[50%] min-h-0 border-e border-n-weak bg-n-solid-1"
          :aria-label="dockTitle"
          data-test="canvas-panel"
        >
          <header
            class="flex items-center justify-between gap-2 px-4 py-3 border-b border-n-weak"
          >
            <h2 class="mb-0 text-sm font-medium truncate text-n-slate-12">
              {{ dockTitle }}
            </h2>
            <Button
              icon="i-lucide-x"
              size="sm"
              color="slate"
              variant="ghost"
              type="button"
              :aria-label="t('CRM_CHATBOTS.DONE')"
              @click="closeDock"
            />
          </header>
          <div class="flex flex-col flex-1 min-h-0 gap-4 p-4 overflow-y-auto">
            <BlockEditor
              v-if="dockMode === 'block'"
              :key="editor.selectedId.value"
            />
            <template v-else>
              <Input
                v-model="form.name"
                :label="t('CRM_CHATBOTS.NAME')"
                :placeholder="t('CRM_CHATBOTS.NAME_PLACEHOLDER')"
                :maxlength="LIMITS.NAME_MAX"
                data-test="chatbot-name"
              />
              <TextArea
                v-model="form.description"
                :label="t('CRM_CHATBOTS.DESCRIPTION')"
                :max-length="LIMITS.DESCRIPTION_MAX"
                auto-height
                min-height="2.5rem"
              />
              <TriggersCard
                :triggers="editor.flow.value.triggers"
                @update:triggers="editor.setTriggers"
              />
            </template>
          </div>
          <footer
            class="flex items-center justify-between gap-2 px-4 py-3 border-t border-n-weak"
          >
            <Button
              v-if="dockMode === 'block'"
              :label="t('CRM_CHATBOTS.EDITOR.DELETE_BLOCK')"
              icon="i-lucide-trash-2"
              size="sm"
              color="slate"
              variant="ghost"
              type="button"
              @click="deleteDocked"
            />
            <Button
              :label="t('CRM_CHATBOTS.DONE')"
              size="sm"
              type="button"
              class="ms-auto"
              @click="closeDock"
            />
          </footer>
        </aside>
        <div class="flex-1 min-w-0 bg-n-background">
          <FlowCanvas
            :open-id="openId"
            :current-block-id="currentBlockId"
            :is-testing="isTesting"
            @edit="openOnBoard"
            @toggle-test="isTesting = !isTesting"
          />
        </div>
        <div
          v-show="isTesting"
          class="flex flex-shrink-0 w-[22rem] max-w-[50%] min-h-0 p-3 border-s border-n-weak"
          data-test="canvas-test-chat"
        >
          <TestChat
            v-if="chatbot"
            class="flex-1 min-w-0"
            :chatbot-id="chatbot.id"
            :get-flow="testFlow"
            @block="currentBlockId = $event"
            @problems="onTestProblems"
          />
        </div>
      </div>
    </div>
    <div
      v-else
      class="grid flex-1 min-h-0 gap-4 px-4 py-4 overflow-auto sm:px-6 lg:grid-cols-[minmax(0,1fr)_22rem]"
    >
      <div class="flex flex-col min-w-0 gap-4 pb-16">
        <p
          v-if="saveError"
          role="alert"
          class="p-3 mb-0 text-sm border rounded-lg border-n-ruby-8 text-n-ruby-11"
          data-test="save-error"
        >
          {{ saveError }}
        </p>
        <Input
          v-model="form.name"
          :label="t('CRM_CHATBOTS.NAME')"
          :placeholder="t('CRM_CHATBOTS.NAME_PLACEHOLDER')"
          :maxlength="LIMITS.NAME_MAX"
          data-test="chatbot-name"
        />
        <TextArea
          v-model="form.description"
          :label="t('CRM_CHATBOTS.DESCRIPTION')"
          :max-length="LIMITS.DESCRIPTION_MAX"
          auto-height
          min-height="2.5rem"
        />
        <ul
          v-if="flowProblems.length"
          role="alert"
          class="flex flex-col gap-1 p-3 m-0 text-sm list-none border rounded-lg border-n-ruby-8 text-n-ruby-11"
          data-test="flow-problems"
        >
          <li v-for="problem in flowProblems" :key="problem">
            {{ problem }}
          </li>
        </ul>
        <TriggersCard
          :triggers="editor.flow.value.triggers"
          @update:triggers="editor.setTriggers"
        />

        <ol class="flex flex-col gap-3 m-0 list-none" data-test="blocks">
          <li v-for="(block, index) in editor.blocks.value" :key="block.id">
            <BlockCard
              :block="block"
              :is-start="editor.flow.value.start === block.id"
              :is-selected="
                panelMode === 'block' && editor.selectedId.value === block.id
              "
              :is-current="currentBlockId === block.id"
              :is-first="index === 0"
              :is-last="index === editor.blocks.value.length - 1"
              @edit="editBlock(block.id)"
              @move-up="editor.move(block.id, -1)"
              @move-down="editor.move(block.id, 1)"
              @duplicate="editor.duplicate(block.id)"
              @remove="editor.remove(block.id)"
              @set-start="editor.setStart(block.id)"
            />
          </li>
        </ol>
        <p
          v-if="!editor.blocks.value.length"
          class="mb-0 text-sm text-center text-n-slate-11"
        >
          {{ t('CRM_CHATBOTS.EDITOR.EMPTY') }}
        </p>
        <div
          v-if="editor.blocks.value.length < LIMITS.MAX_BLOCKS"
          class="flex flex-col gap-2"
        >
          <Button
            :label="t('CRM_CHATBOTS.EDITOR.ADD_BLOCK')"
            icon="i-lucide-plus"
            size="sm"
            color="slate"
            variant="faded"
            type="button"
            class="self-start"
            :aria-expanded="showAddMenu"
            data-test="add-block"
            @click="showAddMenu = !showAddMenu"
          />
          <div
            v-if="showAddMenu"
            class="grid grid-cols-2 gap-2 sm:grid-cols-5"
            data-test="block-types"
          >
            <button
              v-for="type in BLOCK_TYPES"
              :key="type"
              type="button"
              class="flex flex-col items-center gap-1 p-3 text-xs border rounded-lg border-n-weak hover:bg-n-alpha-1 text-n-slate-12"
              :data-test="`add-${type}`"
              @click="addBlock(type)"
            >
              <Icon :icon="BLOCK_ICONS[type]" class="size-5 text-n-slate-11" />
              {{ t(`CRM_CHATBOTS.BLOCKS.${type}`) }}
            </button>
          </div>
        </div>
      </div>

      <div class="lg:sticky lg:top-0 lg:h-[calc(100vh-10rem)]">
        <TestChat
          v-if="chatbot"
          :chatbot-id="chatbot.id"
          :get-flow="testFlow"
          @block="currentBlockId = $event"
          @problems="onTestProblems"
        />
      </div>
    </div>

    <SidePanel
      ref="panelRef"
      :title="panelTitle"
      width="lg"
      @close="onPanelClose"
    >
      <BlockEditor v-if="panelMode === 'block'" />
      <div v-else-if="panelMode === 'versions'" class="flex flex-col gap-2">
        <div v-if="isLoadingVersions" class="flex justify-center py-6">
          <Spinner />
        </div>
        <p v-else-if="!versions.length" class="mb-0 text-sm text-n-slate-11">
          {{ t('CRM_CHATBOTS.VERSIONS.EMPTY') }}
        </p>
        <ul v-else class="flex flex-col gap-2 m-0 list-none">
          <li
            v-for="version in versions"
            :key="version.id"
            class="flex items-center gap-2 p-3 border rounded-lg border-n-weak"
            data-test="version"
          >
            <span class="flex flex-col flex-1 min-w-0 text-sm">
              <span class="font-medium text-n-slate-12">
                {{
                  t('CRM_CHATBOTS.VERSIONS.NUMBER', { number: version.number })
                }}
                <span v-if="version.current" class="text-xs text-n-teal-11">
                  · {{ t('CRM_CHATBOTS.VERSIONS.CURRENT') }}
                </span>
              </span>
              <span class="text-xs text-n-slate-11">
                {{ formatDateTime(locale, version.created_at) }}
                <template v-if="version.user_name">
                  · {{ version.user_name }}
                </template>
              </span>
            </span>
            <Button
              :label="t('CRM_CHATBOTS.VERSIONS.RESTORE')"
              size="xs"
              color="slate"
              variant="faded"
              type="button"
              @click="askRestore(version)"
            />
          </li>
        </ul>
      </div>
      <template #footer>
        <div class="flex items-center justify-between gap-2">
          <Button
            v-if="panelMode === 'block'"
            :label="t('CRM_CHATBOTS.EDITOR.DELETE_BLOCK')"
            icon="i-lucide-trash-2"
            size="sm"
            color="slate"
            variant="ghost"
            type="button"
            @click="deleteSelected"
          />
          <Button
            :label="t('CRM_CHATBOTS.DONE')"
            size="sm"
            type="button"
            class="ms-auto"
            @click="closePanel"
          />
        </div>
      </template>
    </SidePanel>

    <Dialog
      ref="publishDialog"
      :title="t('CRM_CHATBOTS.PUBLISH_CONFIRM.TITLE')"
      :description="t('CRM_CHATBOTS.PUBLISH_CONFIRM.DESCRIPTION')"
      :confirm-button-label="t('CRM_CHATBOTS.EDITOR.PUBLISH')"
      :cancel-button-label="t('CRM_CHATBOTS.CANCEL')"
      @confirm="publish"
    />
    <Dialog
      ref="discardDialog"
      type="alert"
      :title="t('CRM_CHATBOTS.DISCARD_CONFIRM.TITLE')"
      :description="t('CRM_CHATBOTS.DISCARD_CONFIRM.DESCRIPTION')"
      :confirm-button-label="t('CRM_CHATBOTS.EDITOR.DISCARD')"
      :cancel-button-label="t('CRM_CHATBOTS.CANCEL')"
      @confirm="discard"
    />
    <Dialog
      ref="restoreDialog"
      :title="t('CRM_CHATBOTS.VERSIONS.RESTORE_TITLE')"
      :description="t('CRM_CHATBOTS.VERSIONS.RESTORE_DESCRIPTION')"
      :confirm-button-label="t('CRM_CHATBOTS.VERSIONS.RESTORE')"
      :cancel-button-label="t('CRM_CHATBOTS.CANCEL')"
      @confirm="restore"
    />
  </main>
</template>
