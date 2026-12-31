<script setup>
import { computed, ref, useTemplateRef } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import CrmKnowledgeFilesAPI from 'dashboard/api/crmKnowledgeFiles';
import Button from 'dashboard/components-next/button/Button.vue';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import TextArea from 'dashboard/components-next/textarea/TextArea.vue';
import KnowledgeSubjectField from './KnowledgeSubjectField.vue';
import { useKnowledgeSubjects } from '../composables/useKnowledgeSubjects';
import { apiErrorMessage } from '../helpers';

// What the AI separated from a file, for a person to check, change and confirm.
// Confirming creates the articles and erases the file for good. Plain text: a
// file is not trusted, so nothing in it becomes a link or a format.
const props = defineProps({
  // Items that fit in the base once the file leaves it.
  room: { type: Number, default: 300 },
  maxTitle: { type: Number, default: 150 },
  maxContent: { type: Number, default: 20000 },
});

const emit = defineEmits(['confirmed']);

const { t } = useI18n();
const { subjectName } = useKnowledgeSubjects();

const dialog = useTemplateRef('dialog');
const file = ref(null);
const token = ref('');
const rows = ref([]);
const isLoading = ref(false);
const hasError = ref(false);
const isSaving = ref(false);
const isAware = ref(false);
const errorMessage = ref('');
// What the person changed stays while the page is open and the topics are the
// same, so closing the dialog by mistake loses nothing.
const kept = new Map();

const included = computed(() => rows.value.filter(row => !row.removed));
const isComplete = computed(() =>
  included.value.every(row => row.title.trim() && row.content.trim())
);
const isOverRoom = computed(() => included.value.length > props.room);
const canConfirm = computed(
  () =>
    !isLoading.value &&
    !hasError.value &&
    included.value.length > 0 &&
    !isOverRoom.value &&
    isComplete.value &&
    isAware.value
);

const load = async () => {
  const { id } = file.value;
  isLoading.value = true;
  hasError.value = false;
  rows.value = [];
  try {
    const { data } = await CrmKnowledgeFilesAPI.show(id);
    if (file.value.id !== id) return;
    token.value = data.payload.topics_token;
    const before = kept.get(id);
    rows.value =
      before?.token === token.value
        ? before.rows
        : data.payload.topics_list.map((topic, key) => ({
            key,
            title: topic.title,
            content: topic.content,
            subject: topic.subject || '',
            removed: false,
            open: false,
          }));
    kept.set(id, { token: token.value, rows: rows.value });
  } catch (error) {
    if (file.value.id !== id) return;
    hasError.value = true;
  }
  isLoading.value = false;
};

const open = chosen => {
  file.value = chosen;
  isAware.value = false;
  errorMessage.value = '';
  dialog.value.open();
  load();
};

const confirm = async () => {
  if (!canConfirm.value || isSaving.value) return;
  isSaving.value = true;
  errorMessage.value = '';
  const { id } = file.value;
  try {
    const { data } = await CrmKnowledgeFilesAPI.confirmTopics(id, {
      token: token.value,
      topics: included.value.map(row => ({
        title: row.title.trim(),
        content: row.content.trim(),
        subject: row.subject || null,
      })),
    });
    kept.delete(id);
    const { created } = data.payload;
    useAlert(t('CRM_KNOWLEDGE.TOPICS.CREATED', { count: created }, created));
    dialog.value.close();
    emit('confirmed');
  } catch (error) {
    errorMessage.value = apiErrorMessage(
      error,
      t('CRM_KNOWLEDGE.GENERIC_ERROR')
    );
    // The topics changed meanwhile: show the current ones.
    if (error?.response?.status === 409) {
      isAware.value = false;
      await load();
    }
  } finally {
    isSaving.value = false;
  }
};

defineExpose({ open });
</script>

<template>
  <Dialog
    ref="dialog"
    type="alert"
    width="3xl"
    overflow-y-auto
    :title="t('CRM_KNOWLEDGE.TOPICS.DIALOG_TITLE')"
    :confirm-button-label="t('CRM_KNOWLEDGE.TOPICS.CONFIRM')"
    :cancel-button-label="t('CRM_KNOWLEDGE.FILES.CLOSE')"
    :disable-confirm-button="!canConfirm"
    :disable-close="isSaving"
    :is-loading="isSaving"
    data-testid="knowledge-topics-dialog"
    @confirm="confirm"
  >
    <template #description>
      <p class="mb-0 text-sm break-words text-n-slate-11">
        {{ file?.name }}
      </p>
    </template>
    <div v-if="isLoading" class="flex justify-center py-10">
      <Spinner />
    </div>
    <div v-else-if="hasError" class="flex flex-col items-center gap-3 py-6">
      <p role="alert" class="mb-0 text-sm text-center text-n-ruby-11">
        {{ t('CRM_KNOWLEDGE.TOPICS.LOAD_ERROR') }}
      </p>
      <Button
        :label="t('CRM_KNOWLEDGE.RETRY')"
        variant="faded"
        size="sm"
        type="button"
        @click="load"
      />
    </div>
    <div v-else class="flex flex-col gap-3">
      <p class="mb-0 text-sm text-n-slate-11">
        {{ t('CRM_KNOWLEDGE.TOPICS.HELP') }}
      </p>
      <ul
        class="flex flex-col m-0 overflow-y-auto list-none border divide-y rounded-lg max-h-[40vh] border-n-weak divide-n-weak"
      >
        <li
          v-for="row in rows"
          :key="row.key"
          data-testid="knowledge-topic"
          class="flex flex-col gap-2 p-3"
        >
          <template v-if="row.open && !row.removed">
            <!-- Enter in a one-line field would confirm the whole dialog. -->
            <div @keydown.enter.prevent>
              <Input
                v-model="row.title"
                :label="t('CRM_KNOWLEDGE.TITLE_LABEL')"
                :maxlength="maxTitle"
                data-testid="knowledge-topic-title"
              />
            </div>
            <KnowledgeSubjectField v-model="row.subject" />
            <TextArea
              v-model="row.content"
              :label="t('CRM_KNOWLEDGE.CONTENT_LABEL')"
              :max-length="maxContent"
              show-character-count
              auto-height
              min-height="8rem"
              max-height="16rem"
              data-testid="knowledge-topic-content"
            />
          </template>
          <template v-else>
            <span
              class="text-sm font-medium break-words"
              :class="
                row.removed ? 'line-through text-n-slate-10' : 'text-n-slate-12'
              "
            >
              {{ row.title }}
            </span>
            <template v-if="!row.removed">
              <span class="text-xs text-n-slate-10">
                {{ subjectName(row.subject) }}
              </span>
              <span
                class="text-xs break-words whitespace-pre-line line-clamp-3 text-n-slate-11"
              >
                {{ row.content }}
              </span>
            </template>
          </template>
          <div class="flex flex-wrap gap-2">
            <Button
              v-if="!row.removed"
              data-testid="knowledge-topic-edit"
              :label="
                row.open
                  ? t('CRM_KNOWLEDGE.TOPICS.DONE')
                  : t('CRM_KNOWLEDGE.TOPICS.EDIT')
              "
              :icon="row.open ? 'i-lucide-check' : 'i-lucide-pencil'"
              :aria-expanded="row.open"
              variant="ghost"
              color="slate"
              size="xs"
              type="button"
              @click="row.open = !row.open"
            />
            <Button
              data-testid="knowledge-topic-remove"
              :label="
                row.removed
                  ? t('CRM_KNOWLEDGE.TOPICS.RESTORE')
                  : t('CRM_KNOWLEDGE.TOPICS.REMOVE')
              "
              :icon="row.removed ? 'i-lucide-undo-2' : 'i-lucide-trash-2'"
              variant="ghost"
              color="slate"
              size="xs"
              type="button"
              @click="row.removed = !row.removed"
            />
          </div>
        </li>
      </ul>
      <p
        class="mb-0 text-sm text-n-slate-12"
        data-testid="knowledge-topics-sum"
      >
        {{
          t(
            'CRM_KNOWLEDGE.TOPICS.SUM',
            { count: included.length, room },
            included.length
          )
        }}
      </p>
      <p v-if="isOverRoom" role="alert" class="mb-0 text-sm text-n-ruby-11">
        {{ t('CRM_KNOWLEDGE.TOPICS.OVER_ROOM') }}
      </p>
      <p v-if="!isComplete" role="alert" class="mb-0 text-sm text-n-ruby-11">
        {{ t('CRM_KNOWLEDGE.TOPICS.INCOMPLETE_TOPIC') }}
      </p>
      <div
        class="flex flex-col gap-2 p-3 text-sm break-words rounded-lg bg-n-ruby-2 text-n-slate-12"
        data-testid="knowledge-topics-warning"
      >
        <p class="mb-0">{{ t('CRM_KNOWLEDGE.TOPICS.ERASE_WARNING') }}</p>
        <p
          v-if="file?.image_pages > 0"
          class="mb-0 font-medium"
          data-testid="knowledge-topics-image-pages"
        >
          {{
            t('CRM_KNOWLEDGE.FILES.IMAGE_PAGES', {
              count: file.image_pages,
              total: file.pages,
            })
          }}
        </p>
        <p class="mb-0">{{ t('CRM_KNOWLEDGE.TOPICS.NOT_READ') }}</p>
      </div>
      <label class="flex items-start gap-2 mb-0 text-sm text-n-slate-12">
        <input
          v-model="isAware"
          type="checkbox"
          class="mt-1 shrink-0"
          data-testid="knowledge-topics-aware"
        />
        <span class="min-w-0">{{ t('CRM_KNOWLEDGE.TOPICS.AWARE') }}</span>
      </label>
      <p
        v-if="errorMessage"
        role="alert"
        class="mb-0 text-sm break-words text-n-ruby-11"
        data-testid="knowledge-topics-error"
      >
        {{ errorMessage }}
      </p>
    </div>
  </Dialog>
</template>
