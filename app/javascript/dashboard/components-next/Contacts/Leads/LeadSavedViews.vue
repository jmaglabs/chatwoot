<script setup>
import { computed, onMounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import CrmLeadViewsAPI from 'dashboard/api/crmLeadViews';
import Button from 'dashboard/components-next/button/Button.vue';
import Checkbox from 'dashboard/components-next/checkbox/Checkbox.vue';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import Select from 'dashboard/components-next/select/Select.vue';
import { isSameLeadView, leadViewFilters, leadViewOf } from './lead';

// "Visões salvas" of the leads page: tab, origin and next step under a name,
// for the person or shared with the team. Only who saved a view or an
// administrator deletes it.
const props = defineProps({
  // The list now: { situation, origin, next_step }.
  current: { type: Object, required: true },
});

const emit = defineEmits(['apply']);

const NAME_LIMIT = 60;

const { t } = useI18n();

const views = ref([]);
const name = ref('');
const shared = ref(false);
const nameError = ref('');
const isSaving = ref(false);
const isDeleting = ref(false);
const saveDialogRef = ref(null);
const deleteDialogRef = ref(null);

const currentFilters = computed(() => leadViewFilters(props.current));
const activeView = computed(() =>
  views.value.find(view => isSameLeadView(view.filters, currentFilters.value))
);
const viewOptions = computed(() =>
  views.value.map(view => ({
    value: view.id,
    label: view.shared
      ? t('CRM_LEADS.SAVED_VIEWS.SHARED_NAME', { name: view.name })
      : view.name,
  }))
);
const selectedId = computed({
  get: () => activeView.value?.id ?? '',
  set: id => {
    const view = views.value.find(item => item.id === Number(id));
    if (view) emit('apply', leadViewOf(view.filters));
  },
});

const load = async () => {
  try {
    const { data } = await CrmLeadViewsAPI.get();
    views.value = data.payload;
  } catch (_) {
    views.value = [];
  }
};

const errorOf = failure =>
  failure?.response?.data?.message || t('CRM_LEADS.SAVED_VIEWS.ERROR');

const openSave = () => {
  name.value = '';
  shared.value = false;
  nameError.value = '';
  saveDialogRef.value.open();
};

const save = async () => {
  const text = name.value.trim();
  if (!text) {
    nameError.value = t('CRM_LEADS.SAVED_VIEWS.NAME_REQUIRED');
    return;
  }
  if (text.length > NAME_LIMIT) {
    nameError.value = t('CRM_LEADS.SAVED_VIEWS.NAME_TOO_LONG', {
      count: NAME_LIMIT,
    });
    return;
  }
  isSaving.value = true;
  try {
    await CrmLeadViewsAPI.create({
      name: text,
      shared: shared.value,
      filters: currentFilters.value,
    });
    saveDialogRef.value.close();
    useAlert(t('CRM_LEADS.SAVED_VIEWS.SAVED'));
    await load();
  } catch (failure) {
    nameError.value = errorOf(failure);
  } finally {
    isSaving.value = false;
  }
};

const remove = async () => {
  isDeleting.value = true;
  try {
    await CrmLeadViewsAPI.delete(activeView.value.id);
    deleteDialogRef.value.close();
    useAlert(t('CRM_LEADS.SAVED_VIEWS.DELETED'));
    await load();
  } catch (failure) {
    useAlert(errorOf(failure));
  } finally {
    isDeleting.value = false;
  }
};

onMounted(load);
</script>

<template>
  <div class="flex flex-wrap items-center gap-2">
    <Select
      v-if="views.length"
      v-model="selectedId"
      :options="viewOptions"
      :placeholder="t('CRM_LEADS.SAVED_VIEWS.PLACEHOLDER')"
      :aria-label="t('CRM_LEADS.SAVED_VIEWS.LABEL')"
      data-testid="lead-saved-views"
    />
    <Button
      v-if="activeView?.can_manage"
      :label="t('CRM_LEADS.SAVED_VIEWS.DELETE')"
      icon="i-lucide-trash-2"
      size="sm"
      color="slate"
      variant="ghost"
      type="button"
      data-testid="lead-view-delete"
      @click="deleteDialogRef.open()"
    />
    <Button
      v-else-if="!activeView"
      :label="t('CRM_LEADS.SAVED_VIEWS.SAVE')"
      icon="i-lucide-bookmark-plus"
      size="sm"
      color="slate"
      variant="faded"
      type="button"
      data-testid="lead-view-save"
      @click="openSave"
    />

    <Dialog
      ref="saveDialogRef"
      :title="t('CRM_LEADS.SAVED_VIEWS.SAVE_TITLE')"
      :description="t('CRM_LEADS.SAVED_VIEWS.SAVE_DESCRIPTION')"
      :confirm-button-label="t('CRM_LEADS.SAVED_VIEWS.SAVE')"
      :is-loading="isSaving"
      @confirm="save"
    >
      <div class="flex flex-col gap-3">
        <Input
          v-model="name"
          :label="t('CRM_LEADS.SAVED_VIEWS.NAME')"
          :placeholder="t('CRM_LEADS.SAVED_VIEWS.NAME_PLACEHOLDER')"
          :message="nameError"
          :message-type="nameError ? 'error' : 'info'"
          :maxlength="NAME_LIMIT"
          data-testid="lead-view-name"
          @enter="save"
        />
        <label class="flex items-center gap-2 text-sm text-n-slate-12">
          <Checkbox v-model="shared" data-testid="lead-view-shared" />
          {{ t('CRM_LEADS.SAVED_VIEWS.SHARE') }}
        </label>
      </div>
    </Dialog>

    <Dialog
      ref="deleteDialogRef"
      type="alert"
      :title="
        t('CRM_LEADS.SAVED_VIEWS.DELETE_TITLE', { name: activeView?.name })
      "
      :description="t('CRM_LEADS.SAVED_VIEWS.DELETE_DESCRIPTION')"
      :confirm-button-label="t('CRM_LEADS.SAVED_VIEWS.DELETE')"
      :is-loading="isDeleting"
      @confirm="remove"
    />
  </div>
</template>
