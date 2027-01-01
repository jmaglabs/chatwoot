<script setup>
import {
  computed,
  nextTick,
  onMounted,
  reactive,
  ref,
  useTemplateRef,
  watch,
} from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import CrmCompanyMemoriesAPI from 'dashboard/api/crmCompanyMemories';
import Button from 'dashboard/components-next/button/Button.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import TextArea from 'dashboard/components-next/textarea/TextArea.vue';
import Switch from 'dashboard/components-next/switch/Switch.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import KnowledgeDeleteDialog from './KnowledgeDeleteDialog.vue';
import KnowledgeSubjectField from './KnowledgeSubjectField.vue';
import KnowledgeSubjectSelect from './KnowledgeSubjectSelect.vue';
import { useKnowledgeSubjects } from '../composables/useKnowledgeSubjects';
import {
  NO_SUBJECT,
  apiErrorMessage,
  countSubjects,
  inSubject,
  normalizeText as normalize,
} from '../helpers';

// Cérebro, "Memória da empresa". Everything here goes whole into
// every answer of every AI agent, so the facts are few and short; long texts
// belong to the knowledge base.
const props = defineProps({
  // The search and the subject filter of the page.
  search: { type: String, default: '' },
  subject: { type: String, default: '' },
  // Shown with the other sections: says which one this is.
  showHeading: { type: Boolean, default: false },
});
// subjects: how many facts each subject has, for the filter of the page.
// summary: the facts and whether they could be read, for the map.
const emit = defineEmits(['subjects', 'summary']);

const { t, locale } = useI18n();
const { subjectName } = useKnowledgeSubjects();

const DEFAULT_META = { max_content: 300, max_items: 30 };

const facts = ref([]);
const meta = ref({ ...DEFAULT_META });
const isLoading = ref(true);
const hasError = ref(false);
// null: no form; 'new': new fact; a number: id of the fact in edition.
const editingId = ref(null);
const form = reactive({ content: '', validUntil: '', subject: '' });
const formElement = ref(null);
const isSaving = ref(false);
const busyId = ref(null);
const deleteDialog = useTemplateRef('deleteDialog');

const isUsed = fact => fact.active && !fact.expired;
const usedCount = computed(() => facts.value.filter(isUsed).length);
const isFull = computed(() => facts.value.length >= meta.value.max_items);
const isEmpty = computed(() => !facts.value.length && editingId.value === null);
const canSave = computed(() => !!form.content.trim() && !isSaving.value);
const term = computed(() => normalize(props.search.trim()));
const filteredFacts = computed(() =>
  facts.value.filter(
    fact =>
      inSubject(fact, props.subject) &&
      normalize(fact.content).includes(term.value)
  )
);
const subjectCounts = computed(() => countSubjects(facts.value));
watch(subjectCounts, counts => emit('subjects', counts), { immediate: true });
const summary = computed(() => ({
  loading: isLoading.value,
  error: hasError.value,
  items: facts.value.map(fact => ({
    kind: 'fact',
    id: fact.id,
    title: '',
    content: fact.content,
    subject: fact.subject,
    active: isUsed(fact),
  })),
}));
watch(summary, value => emit('summary', value), { immediate: true });

const load = async () => {
  isLoading.value = true;
  hasError.value = false;
  try {
    const { data } = await CrmCompanyMemoriesAPI.get();
    facts.value = data.payload || [];
    meta.value = { ...DEFAULT_META, ...(data.meta || {}) };
  } catch (error) {
    hasError.value = true;
  } finally {
    isLoading.value = false;
  }
};

// The form sits above the list: from a fact far down it would open out of sight.
const openForm = async (fact = null) => {
  editingId.value = fact ? fact.id : 'new';
  form.content = fact?.content || '';
  form.validUntil = fact?.valid_until || '';
  if (fact) form.subject = fact.subject || '';
  else form.subject = props.subject === NO_SUBJECT ? '' : props.subject;
  await nextTick();
  formElement.value?.scrollIntoView?.({ block: 'nearest' });
};

const closeForm = () => {
  editingId.value = null;
  form.content = '';
  form.validUntil = '';
  form.subject = '';
};

const showError = error =>
  useAlert(apiErrorMessage(error, t('CRM_COMPANY_MEMORY.GENERIC_ERROR')));

const replaceFact = saved => {
  facts.value = facts.value.map(fact => (fact.id === saved.id ? saved : fact));
};

const save = async () => {
  if (!canSave.value) return;
  isSaving.value = true;
  const payload = {
    content: form.content.trim(),
    valid_until: form.validUntil || null,
    subject: form.subject || null,
  };
  try {
    if (editingId.value === 'new') {
      const { data } = await CrmCompanyMemoriesAPI.create(payload);
      facts.value = [...facts.value, data.payload];
    } else {
      const { data } = await CrmCompanyMemoriesAPI.update(
        editingId.value,
        payload
      );
      replaceFact(data.payload);
    }
    closeForm();
    useAlert(t('CRM_COMPANY_MEMORY.SAVED'));
  } catch (error) {
    showError(error);
  } finally {
    isSaving.value = false;
  }
};

const toggleActive = async (fact, active) => {
  busyId.value = fact.id;
  try {
    const { data } = await CrmCompanyMemoriesAPI.update(fact.id, { active });
    replaceFact(data.payload);
  } catch (error) {
    showError(error);
  } finally {
    busyId.value = null;
  }
};

// Filing is not editing: who saved it and when stay.
const fileFact = async (fact, subject) => {
  busyId.value = fact.id;
  try {
    const { data } = await CrmCompanyMemoriesAPI.update(fact.id, { subject });
    replaceFact(data.payload);
    useAlert(t('CRM_AI_KNOWLEDGE.MOVED', { subject: subjectName(subject) }));
  } catch (error) {
    showError(error);
  } finally {
    busyId.value = null;
  }
};

const remove = async fact => {
  busyId.value = fact.id;
  try {
    await CrmCompanyMemoriesAPI.delete(fact.id);
    facts.value = facts.value.filter(row => row.id !== fact.id);
    if (editingId.value === fact.id) closeForm();
    useAlert(t('CRM_COMPANY_MEMORY.DELETED'));
  } catch (error) {
    showError(error);
  } finally {
    busyId.value = null;
  }
};

const askToRemove = fact =>
  deleteDialog.value.ask({
    title: t('CRM_COMPANY_MEMORY.CONFIRM_DELETE'),
    description: t('CRM_AI_KNOWLEDGE.DELETE_FACT', { name: fact.content }),
    action: () => remove(fact),
  });

const formatDay = date =>
  new Intl.DateTimeFormat(locale.value.replace('_', '-'), {
    dateStyle: 'short',
  }).format(date);

// A day without time: read as UTC it would show the day before.
const validUntil = fact => {
  const [year, month, day] = fact.valid_until.split('-').map(Number);
  return formatDay(new Date(year, month - 1, day));
};

const savedBy = fact => {
  const date = formatDay(new Date(fact.updated_at * 1000));
  return fact.updated_by
    ? t('CRM_COMPANY_MEMORY.SAVED_BY', { name: fact.updated_by, date })
    : date;
};

onMounted(load);
defineExpose({ load });
</script>

<template>
  <section class="flex flex-col gap-4" data-testid="company-memory">
    <h2 v-if="showHeading" class="mb-0 text-base font-medium text-n-slate-12">
      {{ t('CRM_AI_KNOWLEDGE.TABS.MEMORY') }}
    </h2>
    <KnowledgeDeleteDialog ref="deleteDialog" />
    <div v-if="isLoading" class="flex justify-center py-10">
      <Spinner />
    </div>
    <div
      v-else-if="hasError"
      class="flex flex-col items-center gap-3 py-10 text-center"
      data-testid="company-memory-error"
    >
      <p role="alert" class="mb-0 text-sm text-n-ruby-11">
        {{ t('CRM_COMPANY_MEMORY.LOAD_ERROR') }}
      </p>
      <Button
        :label="t('CRM_COMPANY_MEMORY.RETRY')"
        variant="faded"
        size="sm"
        type="button"
        @click="load"
      />
    </div>
    <template v-else>
      <div
        v-if="!isEmpty"
        class="flex flex-wrap items-center justify-between gap-2"
      >
        <p
          class="mb-0 text-xs text-n-slate-11"
          data-testid="company-memory-count"
        >
          {{
            t('CRM_COMPANY_MEMORY.COUNT', {
              count: facts.length,
              max: meta.max_items,
              used: usedCount,
            })
          }}
        </p>
        <Button
          data-testid="company-memory-new"
          :label="t('CRM_COMPANY_MEMORY.NEW')"
          icon="i-lucide-plus"
          size="sm"
          type="button"
          :disabled="isFull || editingId === 'new'"
          @click="openForm()"
        />
      </div>

      <form
        v-if="editingId !== null"
        ref="formElement"
        class="flex flex-col gap-3 p-4 border rounded-xl border-n-weak bg-n-alpha-1"
        data-testid="company-memory-form"
        @submit.prevent="save"
      >
        <TextArea
          v-model="form.content"
          :label="t('CRM_COMPANY_MEMORY.CONTENT_LABEL')"
          :placeholder="t('CRM_COMPANY_MEMORY.CONTENT_PLACEHOLDER')"
          :max-length="meta.max_content"
          show-character-count
          auto-height
          min-height="4rem"
          max-height="12rem"
          data-testid="company-memory-content"
        />
        <Input
          v-model="form.validUntil"
          type="date"
          class="w-full sm:max-w-60"
          custom-input-class="dark:[color-scheme:dark]"
          :label="t('CRM_COMPANY_MEMORY.VALID_UNTIL_LABEL')"
          data-testid="company-memory-valid-until"
        />
        <KnowledgeSubjectField v-model="form.subject" />
        <div class="flex flex-wrap gap-2">
          <Button
            data-testid="company-memory-save"
            type="submit"
            size="sm"
            :label="t('CRM_COMPANY_MEMORY.SAVE')"
            :disabled="!canSave"
            :is-loading="isSaving"
          />
          <Button
            type="button"
            size="sm"
            variant="faded"
            color="slate"
            :label="t('CRM_COMPANY_MEMORY.CANCEL')"
            @click="closeForm"
          />
        </div>
      </form>

      <div
        v-if="isEmpty"
        data-testid="company-memory-empty"
        class="flex flex-col items-center gap-4 px-4 py-10 text-center border border-dashed rounded-xl border-n-strong"
      >
        <div class="flex flex-col w-full max-w-md gap-1">
          <p class="mb-0 text-sm font-medium text-n-slate-12">
            {{ t('CRM_COMPANY_MEMORY.EMPTY') }}
          </p>
          <p class="mb-0 text-sm text-n-slate-11">
            {{ t('CRM_COMPANY_MEMORY.EMPTY_HINT') }}
          </p>
        </div>
        <Button
          data-testid="company-memory-new"
          :label="t('CRM_COMPANY_MEMORY.NEW')"
          icon="i-lucide-plus"
          size="sm"
          type="button"
          @click="openForm()"
        />
      </div>

      <p
        v-if="facts.length && !filteredFacts.length"
        data-testid="company-memory-no-results"
        class="py-6 mb-0 text-sm text-center text-n-slate-11"
      >
        {{
          term
            ? t('CRM_AI_KNOWLEDGE.NO_FACT_FOUND')
            : t('CRM_AI_KNOWLEDGE.NOTHING_IN_SUBJECT')
        }}
      </p>
      <ul
        v-if="filteredFacts.length"
        class="flex flex-col m-0 list-none border divide-y rounded-xl border-n-weak divide-n-weak"
      >
        <li
          v-for="fact in filteredFacts"
          :key="fact.id"
          data-testid="company-memory-row"
          class="flex flex-col gap-2 px-4 py-3"
        >
          <div class="flex items-start gap-3">
            <div class="flex flex-col flex-1 min-w-0 gap-1">
              <span
                class="text-sm break-words"
                :class="isUsed(fact) ? 'text-n-slate-12' : 'text-n-slate-10'"
              >
                {{ fact.content }}
              </span>
              <span class="text-xs break-words text-n-slate-11">
                {{ savedBy(fact) }}
              </span>
            </div>
            <Switch
              :model-value="fact.active"
              class="mt-1"
              :disabled="busyId === fact.id"
              :aria-label="t('CRM_COMPANY_MEMORY.ACTIVE')"
              :title="t('CRM_COMPANY_MEMORY.ACTIVE')"
              data-testid="company-memory-active"
              @update:model-value="value => toggleActive(fact, value)"
            />
          </div>
          <div class="flex flex-wrap items-center gap-2">
            <span
              v-if="!fact.active"
              class="px-2 py-0.5 text-xs rounded-full bg-n-alpha-2 text-n-slate-11"
            >
              {{ t('CRM_COMPANY_MEMORY.OFF') }}
            </span>
            <span
              v-if="fact.valid_until"
              data-testid="company-memory-validity"
              class="px-2 py-0.5 text-xs rounded-full"
              :class="
                fact.expired
                  ? 'bg-n-amber-3 text-n-amber-11'
                  : 'bg-n-alpha-2 text-n-slate-11'
              "
            >
              {{
                fact.expired
                  ? t('CRM_COMPANY_MEMORY.EXPIRED', { date: validUntil(fact) })
                  : t('CRM_COMPANY_MEMORY.VALID_UNTIL', {
                      date: validUntil(fact),
                    })
              }}
            </span>
            <KnowledgeSubjectSelect
              :subject="fact.subject"
              :name="fact.content"
              :disabled="busyId === fact.id"
              @change="value => fileFact(fact, value)"
            />
            <Button
              data-testid="company-memory-edit"
              :label="t('CRM_COMPANY_MEMORY.EDIT')"
              icon="i-lucide-pencil"
              variant="ghost"
              color="slate"
              size="xs"
              type="button"
              @click="openForm(fact)"
            />
            <Button
              data-testid="company-memory-delete"
              :label="t('CRM_COMPANY_MEMORY.DELETE')"
              icon="i-lucide-trash-2"
              variant="ghost"
              color="slate"
              size="xs"
              type="button"
              :disabled="busyId === fact.id"
              @click="askToRemove(fact)"
            />
          </div>
        </li>
      </ul>
    </template>
  </section>
</template>
