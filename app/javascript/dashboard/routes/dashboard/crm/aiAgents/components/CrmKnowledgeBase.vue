<script setup>
import { computed, onMounted, reactive, ref, useTemplateRef, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import CrmKnowledgeFilesAPI from 'dashboard/api/crmKnowledgeFiles';
import CrmKnowledgeItemsAPI from 'dashboard/api/crmKnowledgeItems';
import Button from 'dashboard/components-next/button/Button.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import TextArea from 'dashboard/components-next/textarea/TextArea.vue';
import Switch from 'dashboard/components-next/switch/Switch.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import KnowledgeDeleteDialog from './KnowledgeDeleteDialog.vue';
import KnowledgeFileRow from './KnowledgeFileRow.vue';
import KnowledgeFileTextDialog from './KnowledgeFileTextDialog.vue';
import KnowledgeSubjectField from './KnowledgeSubjectField.vue';
import KnowledgeSubjectSelect from './KnowledgeSubjectSelect.vue';
import KnowledgeTopicsDialog from './KnowledgeTopicsDialog.vue';
import { formatUsd } from '../../../settings/crmAi/helpers';
import { useFileDrop } from '../composables/useFileDrop';
import { useKnowledgeFiles } from '../composables/useKnowledgeFiles';
import { useKnowledgeSubjects } from '../composables/useKnowledgeSubjects';
import {
  NO_SUBJECT,
  apiErrorMessage,
  countSubjects,
  inSubject,
  normalizeText as normalize,
} from '../helpers';

// Cérebro, "Base de conhecimento": articles and files of the account that the CRM AI agents and "Sugerir resposta" read as facts.
const props = defineProps({
  // The search and the subject filter of the page.
  search: { type: String, default: '' },
  subject: { type: String, default: '' },
  // Shown with the other sections: says which one this is.
  showHeading: { type: Boolean, default: false },
});
// subjects: how many items each subject has, for the filter of the page.
// summary: the same, texts and files apart, and the items, for the map.
// chosen: files were added (picked or dropped), so the page can show them.
const emit = defineEmits(['subjects', 'summary', 'chosen']);

const { t, locale } = useI18n();
const { subjectName } = useKnowledgeSubjects();

const DEFAULT_META = { max_title: 150, max_content: 20000, max_items: 300 };

const items = ref([]);
const meta = ref({ ...DEFAULT_META });
const isLoading = ref(true);
const hasError = ref(false);
// null: no form; 'new': new article; a number: id of the article in edition.
const editingId = ref(null);
const form = reactive({ title: '', content: '', subject: '' });
const isSaving = ref(false);
const busyId = ref(null);
const deleteDialog = useTemplateRef('deleteDialog');

const {
  files,
  queue,
  refused,
  accept,
  maxMegabytes,
  load: loadFiles,
  add: addFiles,
  update: updateFile,
  remove: removeFile,
  startTopics,
  discardTopics,
} = useKnowledgeFiles();
const busyFileId = ref(null);
const fileInput = useTemplateRef('fileInput');
const textDialog = useTemplateRef('textDialog');
const topicsDialog = useTemplateRef('topicsDialog');
const isOrganizing = ref(false);
// Why the account has no AI to read a new file, or null.
const aiBlocked = computed(() => meta.value.ai_blocked || null);
const blockedMessage = computed(
  () =>
    ({
      disabled: t('CRM_KNOWLEDGE.AI_BLOCKED.DISABLED'),
      provider_missing: t('CRM_KNOWLEDGE.AI_BLOCKED.PROVIDER_MISSING'),
      over_budget: t('CRM_KNOWLEDGE.AI_BLOCKED.OVER_BUDGET'),
    })[aiBlocked.value]
);

const term = computed(() => normalize(props.search.trim()));
const filteredItems = computed(() =>
  items.value.filter(
    item =>
      inSubject(item, props.subject) &&
      normalize(`${item.title} ${item.content}`).includes(term.value)
  )
);
const filteredFiles = computed(() =>
  files.value.filter(
    file =>
      inSubject(file, props.subject) &&
      normalize(file.name).includes(term.value)
  )
);
// What is added while a subject is chosen goes into it.
const filterSubject = computed(() =>
  props.subject && props.subject !== NO_SUBJECT ? props.subject : ''
);
const subjectCounts = computed(() =>
  countSubjects([...items.value, ...files.value])
);
watch(subjectCounts, counts => emit('subjects', counts), { immediate: true });
const summary = computed(() => ({
  loading: isLoading.value,
  error: hasError.value,
  texts: countSubjects(items.value),
  files: countSubjects(files.value),
  aiBlocked: aiBlocked.value,
  // A topic keeps the name of the file it came from, which links the two.
  items: [
    ...items.value.map(item => ({
      kind: 'text',
      id: item.id,
      title: item.title,
      content: item.content,
      source: item.file_name,
      subject: item.subject,
      active: item.active,
    })),
    ...files.value.map(file => ({
      kind: 'file',
      id: file.id,
      title: file.name,
      content: '',
      source: file.name,
      subject: file.subject,
      active: file.active,
    })),
  ],
}));
watch(summary, value => emit('summary', value), { immediate: true });

// A file counts as one item, whatever its size.
const totalCount = computed(() => items.value.length + files.value.length);
const activeCount = computed(
  () =>
    items.value.filter(item => item.active).length +
    files.value.filter(file => file.active && file.status === 'ready').length
);
const isFull = computed(() => totalCount.value >= meta.value.max_items);
const isEmpty = computed(
  () => !totalCount.value && !queue.value.length && editingId.value === null
);
const canSave = computed(
  () => !!form.title.trim() && !!form.content.trim() && !isSaving.value
);

const refresh = async () => {
  const [{ data }] = await Promise.all([
    CrmKnowledgeItemsAPI.get(),
    loadFiles(),
  ]);
  items.value = data.payload || [];
  meta.value = { ...DEFAULT_META, ...(data.meta || {}) };
};

const load = async () => {
  isLoading.value = true;
  hasError.value = false;
  try {
    await refresh();
  } catch (error) {
    hasError.value = true;
  } finally {
    isLoading.value = false;
  }
};

const openForm = (item = null) => {
  editingId.value = item ? item.id : 'new';
  form.title = item ? item.title : '';
  form.content = item ? item.content : '';
  form.subject = item ? item.subject || '' : filterSubject.value;
};

const closeForm = () => {
  editingId.value = null;
  form.title = '';
  form.content = '';
  form.subject = '';
};

const replaceItem = saved => {
  const others = items.value.filter(item => item.id !== saved.id);
  items.value = [saved, ...others];
};

const save = async () => {
  if (!canSave.value) return;
  isSaving.value = true;
  const payload = {
    title: form.title.trim(),
    content: form.content.trim(),
    subject: form.subject || null,
  };
  try {
    const { data } =
      editingId.value === 'new'
        ? await CrmKnowledgeItemsAPI.create(payload)
        : await CrmKnowledgeItemsAPI.update(editingId.value, payload);
    replaceItem(data.payload);
    closeForm();
    useAlert(t('CRM_KNOWLEDGE.SAVED'));
  } catch (error) {
    useAlert(apiErrorMessage(error, t('CRM_KNOWLEDGE.GENERIC_ERROR')));
  } finally {
    isSaving.value = false;
  }
};

const toggleActive = async (item, active) => {
  busyId.value = item.id;
  try {
    const { data } = await CrmKnowledgeItemsAPI.update(item.id, {
      active,
      revision: item.revision,
    });
    items.value = items.value.map(row =>
      row.id === item.id ? data.payload : row
    );
    // A new version turned the article it takes the place of off.
    if (active && item.replaces_title) await load();
  } catch (error) {
    useAlert(apiErrorMessage(error, t('CRM_KNOWLEDGE.GENERIC_ERROR')));
    // The text is not the one on the screen any more: show the current one.
    if (error?.response?.status === 409) await load();
  } finally {
    busyId.value = null;
  }
};

const movedMessage = subject =>
  t('CRM_AI_KNOWLEDGE.MOVED', { subject: subjectName(subject) });

// Stays where it is in the list: filing is not editing.
const fileItem = async (item, subject) => {
  busyId.value = item.id;
  try {
    const { data } = await CrmKnowledgeItemsAPI.update(item.id, { subject });
    items.value = items.value.map(row =>
      row.id === item.id ? data.payload : row
    );
    useAlert(movedMessage(subject));
  } catch (error) {
    useAlert(apiErrorMessage(error, t('CRM_KNOWLEDGE.GENERIC_ERROR')));
  } finally {
    busyId.value = null;
  }
};

const remove = async item => {
  busyId.value = item.id;
  try {
    await CrmKnowledgeItemsAPI.delete(item.id);
    items.value = items.value.filter(row => row.id !== item.id);
    if (editingId.value === item.id) closeForm();
    useAlert(t('CRM_KNOWLEDGE.DELETED'));
  } catch (error) {
    useAlert(apiErrorMessage(error, t('CRM_KNOWLEDGE.GENERIC_ERROR')));
  } finally {
    busyId.value = null;
  }
};

const askToRemove = item =>
  deleteDialog.value.ask({
    title: t('CRM_KNOWLEDGE.CONFIRM_DELETE'),
    description: t('CRM_AI_KNOWLEDGE.DELETE_ARTICLE', { name: item.title }),
    action: () => remove(item),
  });

const alertFull = () =>
  useAlert(t('CRM_KNOWLEDGE.FULL', { max: meta.value.max_items }));

const sendFiles = chosen => {
  if (!chosen?.length || isLoading.value || hasError.value) return;
  if (aiBlocked.value) {
    useAlert(blockedMessage.value);
    return;
  }
  if (isFull.value) {
    alertFull();
    return;
  }
  addFiles(chosen, filterSubject.value || null);
  emit('chosen');
};

const onFilesChosen = event => {
  // The list is live: clearing the input would empty it.
  const chosen = Array.from(event.target.files);
  event.target.value = '';
  sendFiles(chosen);
};

// The whole page: a file dropped beside the list would open in the browser.
const { isOver: isOverDropZone } = useFileDrop(sendFiles);

// For the map's "teach something new" and its retry.
defineExpose({
  // A form already open is only shown: opening it again would erase the draft.
  openForm: () => {
    if (editingId.value !== null) return;
    if (isFull.value) alertFull();
    else openForm();
  },
  chooseFile: () => fileInput.value?.click(),
  load,
});

const withFile = async (file, action) => {
  busyFileId.value = file.id;
  try {
    await action();
  } catch (error) {
    useAlert(apiErrorMessage(error, t('CRM_KNOWLEDGE.GENERIC_ERROR')));
  } finally {
    busyFileId.value = null;
  }
};

const toggleFile = (file, active) =>
  withFile(file, () => updateFile(file, { active }));

const fileFile = (file, subject) =>
  withFile(file, async () => {
    await updateFile(file, { subject });
    useAlert(movedMessage(subject));
  });

const deleteFile = file =>
  withFile(file, async () => {
    await removeFile(file);
    useAlert(t('CRM_KNOWLEDGE.FILES.DELETED'));
  });

const askToRemoveFile = file =>
  deleteDialog.value.ask({
    title: t('CRM_KNOWLEDGE.FILES.CONFIRM_DELETE'),
    description: t('CRM_AI_KNOWLEDGE.DELETE_FILE', { name: file.name }),
    action: () => deleteFile(file),
  });

const organizeFile = file => withFile(file, () => startTopics(file));

// A file kept from before: says what it costs and what happens to the file.
const askToConvert = file =>
  withFile(file, async () => {
    const { data } = await CrmKnowledgeFilesAPI.show(file.id);
    const { calls, cost_cents: cents } = data.payload.estimate;
    const cost =
      cents === null
        ? t('CRM_KNOWLEDGE.TOPICS.NO_COST', { calls }, calls)
        : t(
            'CRM_KNOWLEDGE.TOPICS.COST',
            { calls, cost: formatUsd(cents, locale.value) },
            calls
          );
    deleteDialog.value.ask({
      title: t('CRM_KNOWLEDGE.TOPICS.CONVERT_TITLE'),
      description: `${t('CRM_KNOWLEDGE.TOPICS.CONVERT_TEXT', { name: file.name })} ${cost}`,
      confirmLabel: t('CRM_KNOWLEDGE.TOPICS.CONVERT_CONFIRM'),
      type: 'edit',
      action: () => organizeFile(file),
    });
  });

// Topics ready to review were already paid for: asks before losing them.
const askToDiscard = file => {
  const discard = () => withFile(file, () => discardTopics(file));
  if (file.topics?.status !== 'ready') {
    discard();
    return;
  }
  deleteDialog.value.ask({
    title: t('CRM_KNOWLEDGE.TOPICS.DISCARD_TITLE'),
    description: t('CRM_KNOWLEDGE.TOPICS.DISCARD_TEXT', { name: file.name }),
    confirmLabel: t('CRM_KNOWLEDGE.TOPICS.DISCARD_CONFIRM'),
    action: discard,
  });
};

const onTopicsConfirmed = async () => {
  try {
    await refresh();
  } catch (error) {
    await load();
  }
};

const organize = async () => {
  isOrganizing.value = true;
  try {
    const { data } = await CrmKnowledgeItemsAPI.organize();
    meta.value = { ...meta.value, unfiled: 0 };
    useAlert(
      data.payload.count
        ? t('CRM_KNOWLEDGE.ORGANIZE.STARTED')
        : t('CRM_KNOWLEDGE.ORGANIZE.NOTHING')
    );
  } catch (error) {
    useAlert(apiErrorMessage(error, t('CRM_KNOWLEDGE.GENERIC_ERROR')));
  } finally {
    isOrganizing.value = false;
  }
};

const askToOrganize = () =>
  deleteDialog.value.ask({
    title: t('CRM_KNOWLEDGE.ORGANIZE.TITLE'),
    description: t('CRM_KNOWLEDGE.ORGANIZE.TEXT'),
    confirmLabel: t('CRM_KNOWLEDGE.ORGANIZE.CONFIRM'),
    type: 'edit',
    action: organize,
  });

const downloadFile = async file => {
  try {
    const { data } = await CrmKnowledgeFilesAPI.download(file.id);
    const url = URL.createObjectURL(data);
    const link = document.createElement('a');
    link.href = url;
    link.download = file.name;
    link.click();
    URL.revokeObjectURL(url);
  } catch (error) {
    useAlert(t('CRM_KNOWLEDGE.FILES.DOWNLOAD_ERROR'));
  }
};

onMounted(load);
</script>

<template>
  <section
    class="flex flex-col gap-4 rounded-xl outline-dashed outline-2 outline-offset-8"
    :class="isOverDropZone ? 'outline-n-brand' : 'outline-transparent'"
    data-testid="crm-knowledge"
  >
    <h2 v-if="showHeading" class="mb-0 text-base font-medium text-n-slate-12">
      {{ t('CRM_AI_KNOWLEDGE.TABS.BASE') }}
    </h2>
    <input
      ref="fileInput"
      type="file"
      multiple
      class="hidden"
      :accept="accept"
      data-testid="knowledge-file-input"
      @change="onFilesChosen"
    />
    <KnowledgeFileTextDialog ref="textDialog" />
    <KnowledgeTopicsDialog
      ref="topicsDialog"
      :room="meta.max_items - totalCount + 1"
      :max-title="meta.max_title"
      :max-content="meta.max_content"
      @confirmed="onTopicsConfirmed"
    />
    <KnowledgeDeleteDialog ref="deleteDialog" />

    <div v-if="isLoading" class="flex justify-center py-10">
      <Spinner />
    </div>
    <div
      v-else-if="hasError"
      class="flex flex-col items-center gap-3 py-10 text-center"
    >
      <p role="alert" class="mb-0 text-sm text-n-ruby-11">
        {{ t('CRM_KNOWLEDGE.LOAD_ERROR') }}
      </p>
      <Button
        :label="t('CRM_KNOWLEDGE.RETRY')"
        variant="faded"
        size="sm"
        type="button"
        @click="load"
      />
    </div>
    <template v-else>
      <p
        v-if="aiBlocked"
        class="p-3 mb-0 text-sm border rounded-xl border-n-amber-6 bg-n-amber-2 text-n-slate-12"
        role="status"
        data-testid="knowledge-ai-blocked"
      >
        {{ blockedMessage }}
      </p>
      <div v-if="!isEmpty" class="flex flex-wrap gap-2">
        <Button
          data-testid="knowledge-new"
          :label="t('CRM_KNOWLEDGE.NEW')"
          icon="i-lucide-plus"
          size="sm"
          type="button"
          :disabled="isFull || editingId === 'new'"
          @click="openForm()"
        />
        <Button
          data-testid="knowledge-upload"
          :label="t('CRM_KNOWLEDGE.FILES.SEND')"
          icon="i-lucide-upload"
          variant="faded"
          size="sm"
          type="button"
          :disabled="isFull || !!aiBlocked"
          @click="fileInput.click()"
        />
        <Button
          v-if="meta.unfiled > 0 && !aiBlocked"
          data-testid="knowledge-organize"
          :label="t('CRM_KNOWLEDGE.ORGANIZE.ACTION')"
          icon="i-lucide-sparkles"
          variant="faded"
          color="slate"
          size="sm"
          type="button"
          :is-loading="isOrganizing"
          :disabled="isOrganizing"
          @click="askToOrganize"
        />
      </div>
      <div v-if="!isEmpty" class="flex flex-col gap-1 text-xs text-n-slate-11">
        <p class="mb-0" data-testid="knowledge-count">
          {{
            t('CRM_KNOWLEDGE.COUNT', {
              count: totalCount,
              max: meta.max_items,
              active: activeCount,
            })
          }}
        </p>
        <p class="mb-0">
          {{ t('CRM_KNOWLEDGE.FILES.HINT', { max: maxMegabytes }) }}
        </p>
        <p class="mb-0">{{ t('CRM_KNOWLEDGE.TOPICS.HINT') }}</p>
      </div>

      <div
        v-if="refused.length"
        role="alert"
        class="flex items-start gap-3 p-3 border rounded-xl border-n-ruby-6 bg-n-ruby-2"
        data-testid="knowledge-refused"
      >
        <div class="flex flex-col flex-1 min-w-0 gap-2 text-sm">
          <span class="font-medium text-n-ruby-11">
            {{ t('CRM_KNOWLEDGE.FILES.REFUSED') }}
          </span>
          <p
            v-for="row in refused"
            :key="row.key"
            class="mb-0 break-words text-n-slate-12"
          >
            <span class="font-medium">{{ row.name }}</span>
            <br />
            {{ row.reason }}
          </p>
        </div>
        <Button
          icon="i-lucide-x"
          variant="ghost"
          color="slate"
          size="xs"
          type="button"
          :aria-label="t('CRM_KNOWLEDGE.FILES.DISMISS')"
          data-testid="knowledge-refused-close"
          @click="refused = []"
        />
      </div>

      <form
        v-if="editingId !== null"
        class="flex flex-col gap-3 p-4 border rounded-xl border-n-weak bg-n-alpha-1"
        data-testid="knowledge-form"
        @submit.prevent="save"
      >
        <Input
          v-model="form.title"
          :label="t('CRM_KNOWLEDGE.TITLE_LABEL')"
          :placeholder="t('CRM_KNOWLEDGE.TITLE_PLACEHOLDER')"
          :maxlength="meta.max_title"
          data-testid="knowledge-title"
        />
        <TextArea
          v-model="form.content"
          :label="t('CRM_KNOWLEDGE.CONTENT_LABEL')"
          :placeholder="t('CRM_KNOWLEDGE.CONTENT_PLACEHOLDER')"
          :max-length="meta.max_content"
          show-character-count
          auto-height
          min-height="8rem"
          max-height="24rem"
          data-testid="knowledge-content"
        />
        <KnowledgeSubjectField v-model="form.subject" />
        <!-- Centred on a phone: the floating menu buttons sit in the corners. -->
        <div class="flex flex-wrap justify-center gap-2 sm:justify-start">
          <Button
            data-testid="knowledge-save"
            type="submit"
            size="sm"
            :label="t('CRM_KNOWLEDGE.SAVE')"
            :disabled="!canSave"
            :is-loading="isSaving"
          />
          <Button
            type="button"
            size="sm"
            variant="faded"
            color="slate"
            :label="t('CRM_KNOWLEDGE.CANCEL')"
            @click="closeForm"
          />
        </div>
      </form>

      <div
        v-if="isEmpty"
        data-testid="knowledge-empty"
        class="flex flex-col items-center gap-4 px-4 py-10 text-center border border-dashed rounded-xl border-n-strong"
      >
        <div class="flex flex-col gap-1 max-w-md w-full">
          <p class="mb-0 text-sm font-medium text-n-slate-12">
            {{ t('CRM_KNOWLEDGE.EMPTY') }}
          </p>
          <p class="mb-0 text-sm text-n-slate-11">
            {{ t('CRM_KNOWLEDGE.EMPTY_HINT') }}
          </p>
        </div>
        <div class="flex flex-wrap justify-center gap-2">
          <Button
            data-testid="knowledge-upload"
            :label="t('CRM_KNOWLEDGE.FILES.SEND')"
            icon="i-lucide-upload"
            size="sm"
            type="button"
            :disabled="!!aiBlocked"
            @click="fileInput.click()"
          />
          <Button
            data-testid="knowledge-new"
            :label="t('CRM_KNOWLEDGE.NEW')"
            icon="i-lucide-plus"
            variant="faded"
            size="sm"
            type="button"
            @click="openForm()"
          />
        </div>
        <p class="mb-0 text-xs max-w-md w-full text-n-slate-11">
          {{ t('CRM_KNOWLEDGE.FILES.HINT', { max: maxMegabytes }) }}
          {{ t('CRM_KNOWLEDGE.TOPICS.HINT') }}
        </p>
      </div>
      <p
        v-else-if="totalCount && !filteredItems.length && !filteredFiles.length"
        data-testid="knowledge-no-results"
        class="py-6 mb-0 text-sm text-center text-n-slate-11"
      >
        {{
          term
            ? t('CRM_KNOWLEDGE.NO_RESULTS')
            : t('CRM_AI_KNOWLEDGE.NOTHING_IN_SUBJECT')
        }}
      </p>

      <h3
        v-if="queue.length || filteredFiles.length"
        class="mt-2 mb-0 text-sm font-medium text-n-slate-12"
      >
        {{ t('CRM_KNOWLEDGE.FILES.TITLE') }}
      </h3>
      <ul
        v-if="queue.length || filteredFiles.length"
        class="flex flex-col m-0 list-none border divide-y rounded-xl border-n-weak divide-n-weak"
      >
        <li
          v-for="(row, index) in queue"
          :key="`sending-${row.key}`"
          data-testid="knowledge-file-sending"
          class="flex items-center gap-3 px-4 py-3"
        >
          <span class="grid flex-shrink-0 size-9 place-content-center">
            <Spinner :size="16" class="text-n-slate-11" />
          </span>
          <div class="flex flex-col flex-1 min-w-0 gap-1">
            <span class="text-sm font-medium break-words text-n-slate-12">
              {{ row.name }}
            </span>
            <span class="text-xs text-n-slate-11">
              {{
                index
                  ? t('CRM_KNOWLEDGE.FILES.WAITING')
                  : t('CRM_KNOWLEDGE.FILES.SENDING')
              }}
            </span>
          </div>
        </li>
        <KnowledgeFileRow
          v-for="file in filteredFiles"
          :key="file.id"
          :file="file"
          :is-busy="busyFileId === file.id"
          :ai-blocked="!!aiBlocked"
          @organize="organizeFile(file)"
          @convert="askToConvert(file)"
          @review="topicsDialog.open(file)"
          @discard="askToDiscard(file)"
          @toggle="active => toggleFile(file, active)"
          @view="textDialog.open(file)"
          @download="downloadFile(file)"
          @remove="askToRemoveFile(file)"
          @subject="value => fileFile(file, value)"
        />
      </ul>

      <h3
        v-if="filteredItems.length && totalCount > items.length"
        class="mt-2 mb-0 text-sm font-medium text-n-slate-12"
      >
        {{ t('CRM_KNOWLEDGE.ARTICLES') }}
      </h3>
      <ul
        v-if="filteredItems.length"
        class="flex flex-col m-0 list-none border divide-y rounded-xl border-n-weak divide-n-weak"
      >
        <li
          v-for="item in filteredItems"
          :key="item.id"
          data-testid="knowledge-row"
          class="flex flex-col gap-2 px-4 py-3"
        >
          <div class="flex items-start gap-3">
            <div class="flex flex-col flex-1 min-w-0 gap-1">
              <span
                class="text-sm font-medium break-words text-n-slate-12"
                :class="{ 'text-n-slate-10': !item.active }"
              >
                {{ item.title }}
              </span>
              <span
                class="text-xs break-words whitespace-pre-line text-n-slate-11"
                :class="{ 'line-clamp-3': !item.revision }"
              >
                {{ item.content }}
              </span>
              <span
                v-if="item.file_name"
                data-testid="knowledge-from-file"
                class="text-xs break-words text-n-slate-10"
              >
                {{
                  t('CRM_KNOWLEDGE.TOPICS.FROM_FILE', { name: item.file_name })
                }}
              </span>
              <span
                v-if="!item.active && item.replaces_title"
                data-testid="knowledge-replaces"
                class="text-xs break-words text-n-amber-11"
              >
                {{
                  t('CRM_KNOWLEDGE.REPLACES', { title: item.replaces_title })
                }}
              </span>
              <span
                v-if="item.replaces_changed"
                data-testid="knowledge-replaces-changed"
                class="text-xs break-words text-n-ruby-11"
              >
                {{ t('CRM_KNOWLEDGE.REPLACES_CHANGED') }}
              </span>
            </div>
            <Switch
              :model-value="item.active"
              class="mt-1"
              :disabled="busyId === item.id"
              :aria-label="t('CRM_KNOWLEDGE.ACTIVE')"
              :title="t('CRM_KNOWLEDGE.ACTIVE')"
              data-testid="knowledge-active"
              @update:model-value="value => toggleActive(item, value)"
            />
          </div>
          <div class="flex flex-wrap items-center gap-2">
            <span
              v-if="!item.active"
              class="px-2 py-0.5 text-xs rounded-full bg-n-alpha-2 text-n-slate-11"
            >
              {{ t('CRM_KNOWLEDGE.OFF') }}
            </span>
            <span
              v-if="item.mcp_access_name"
              data-testid="knowledge-by-mcp"
              class="min-w-0 px-2 py-0.5 text-xs break-words rounded-xl bg-n-amber-3 text-n-amber-11"
            >
              {{ t('CRM_KNOWLEDGE.BY_MCP', { name: item.mcp_access_name }) }}
            </span>
            <span
              v-if="item.crm_ai_agent_name"
              data-testid="knowledge-only-agent"
              class="min-w-0 px-2 py-0.5 text-xs break-words rounded-full bg-n-alpha-2 text-n-slate-11"
            >
              {{
                t('CRM_KNOWLEDGE.ONLY_AGENT', { name: item.crm_ai_agent_name })
              }}
            </span>
            <KnowledgeSubjectSelect
              :subject="item.subject"
              :name="item.title"
              :disabled="busyId === item.id"
              @change="value => fileItem(item, value)"
            />
            <Button
              data-testid="knowledge-edit"
              :label="t('CRM_KNOWLEDGE.EDIT')"
              icon="i-lucide-pencil"
              variant="ghost"
              color="slate"
              size="xs"
              type="button"
              @click="openForm(item)"
            />
            <Button
              data-testid="knowledge-delete"
              :label="t('CRM_KNOWLEDGE.DELETE')"
              icon="i-lucide-trash-2"
              variant="ghost"
              color="slate"
              size="xs"
              type="button"
              :disabled="busyId === item.id"
              @click="askToRemove(item)"
            />
          </div>
        </li>
      </ul>
    </template>
  </section>
</template>
