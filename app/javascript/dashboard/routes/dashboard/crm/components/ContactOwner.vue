<script setup>
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import CrmContactOwnerAPI from 'dashboard/api/crmContactOwner';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';

// "Vendedor" block of the conversation sidebar: the person of the team who
// owns the contact. Everyone sees it; administrators set, change or remove it.
// The choice starts empty: nobody is picked for the admin.
const props = defineProps({
  contactId: { type: [Number, String], default: null },
});

const { t } = useI18n();

const owner = ref(null);
const people = ref([]);
const canManage = ref(false);
const isLoading = ref(false);
const hasLoaded = ref(false);
const hasError = ref(false);
const isEditing = ref(false);
const isConfirming = ref(false);
const isSaving = ref(false);
const choice = ref('');
let loadCount = 0;

const canSave = computed(() => choice.value !== '' && !isSaving.value);
const errorMessage = error =>
  error?.response?.data?.message || t('CRM_CONTACT_OWNER.GENERIC_ERROR');

const apply = data => {
  owner.value = data.payload || null;
  canManage.value = !!data.meta?.can_manage;
  people.value = data.meta?.people || [];
};

const load = async () => {
  if (!props.contactId) return;
  loadCount += 1;
  const current = loadCount;
  isLoading.value = true;
  try {
    const { data } = await CrmContactOwnerAPI.show(props.contactId);
    if (current !== loadCount) return;
    apply(data);
    hasError.value = false;
    hasLoaded.value = true;
  } catch (error) {
    if (current !== loadCount) return;
    hasError.value = true;
  } finally {
    if (current === loadCount) isLoading.value = false;
  }
};

const startEdit = () => {
  choice.value = '';
  isConfirming.value = false;
  isEditing.value = true;
};

const closeEdit = () => {
  isEditing.value = false;
  choice.value = '';
};

const save = async () => {
  if (!canSave.value) return;
  const contactId = props.contactId;
  isSaving.value = true;
  try {
    const { data } = await CrmContactOwnerAPI.set(contactId, choice.value);
    if (contactId !== props.contactId) return;
    apply(data);
    closeEdit();
  } catch (error) {
    useAlert(errorMessage(error));
  } finally {
    isSaving.value = false;
  }
};

const remove = async () => {
  const contactId = props.contactId;
  isSaving.value = true;
  try {
    await CrmContactOwnerAPI.remove(contactId);
    if (contactId !== props.contactId) return;
    owner.value = null;
  } catch (error) {
    useAlert(errorMessage(error));
  } finally {
    isSaving.value = false;
    isConfirming.value = false;
  }
};

watch(
  () => props.contactId,
  () => {
    owner.value = null;
    people.value = [];
    canManage.value = false;
    hasLoaded.value = false;
    hasError.value = false;
    isConfirming.value = false;
    closeEdit();
    load();
  },
  { immediate: true }
);
</script>

<template>
  <section
    class="flex flex-col gap-2"
    aria-labelledby="crm-contact-owner-title"
    data-testid="contact-owner"
  >
    <header class="flex items-center gap-2">
      <Icon icon="i-lucide-user-round-check" class="size-4 text-n-slate-11" />
      <h3
        id="crm-contact-owner-title"
        class="mb-0 text-sm font-medium text-n-slate-12"
      >
        {{ t('CRM_CONTACT_OWNER.TITLE') }}
      </h3>
      <Spinner v-if="isLoading" :size="14" class="text-n-slate-10" />
    </header>

    <p class="mb-0 text-xs text-n-slate-11">
      {{ t('CRM_CONTACT_OWNER.HINT') }}
    </p>

    <p
      v-if="hasError && !hasLoaded"
      role="alert"
      class="mb-0 text-xs text-n-ruby-11"
    >
      {{ t('CRM_CONTACT_OWNER.LOAD_ERROR') }}
      <button type="button" class="p-0 underline text-n-ruby-11" @click="load">
        {{ t('CRM_CONTACT_OWNER.RETRY') }}
      </button>
    </p>
    <template v-else-if="hasLoaded">
      <form
        v-if="isEditing"
        class="flex flex-col gap-2"
        data-testid="owner-form"
        @submit.prevent="save"
      >
        <select
          v-model="choice"
          class="w-full px-3 py-2 mb-0 text-sm border rounded-lg bg-n-alpha-black2 border-n-weak text-n-slate-12 focus:outline-none focus:border-n-brand"
          :aria-label="t('CRM_CONTACT_OWNER.CHOOSE')"
          data-testid="owner-select"
        >
          <option value="" disabled>
            {{ t('CRM_CONTACT_OWNER.CHOOSE') }}
          </option>
          <option v-for="person in people" :key="person.id" :value="person.id">
            {{ person.name }}
          </option>
        </select>
        <div class="flex flex-wrap items-center gap-2">
          <button
            type="submit"
            class="px-2 py-1 text-xs font-medium text-white rounded-md bg-n-brand disabled:opacity-50"
            :disabled="!canSave"
            data-testid="owner-save"
          >
            {{ t('CRM_CONTACT_OWNER.SAVE') }}
          </button>
          <button
            type="button"
            class="px-2 py-1 text-xs rounded-md text-n-slate-11 hover:bg-n-alpha-2"
            @click="closeEdit"
          >
            {{ t('CRM_CONTACT_OWNER.CANCEL') }}
          </button>
        </div>
      </form>
      <template v-else>
        <div
          v-if="owner"
          class="flex flex-col min-w-0"
          data-testid="owner-name"
        >
          <span class="text-sm break-words text-n-slate-12">
            {{ owner.name }}
          </span>
          <span
            v-if="owner.assigned_by"
            class="text-xs break-words text-n-slate-10"
          >
            {{ t('CRM_CONTACT_OWNER.BY', { name: owner.assigned_by }) }}
          </span>
        </div>
        <p v-else class="mb-0 text-xs text-n-slate-11" data-testid="owner-none">
          {{ t('CRM_CONTACT_OWNER.NONE') }}
        </p>
        <div
          v-if="canManage && isConfirming"
          class="flex flex-wrap items-center gap-1"
        >
          <span class="text-xs text-n-ruby-11">
            {{ t('CRM_CONTACT_OWNER.CONFIRM_REMOVE') }}
          </span>
          <button
            type="button"
            class="px-1.5 py-0.5 text-xs rounded bg-n-ruby-9 text-white disabled:opacity-50"
            :disabled="isSaving"
            data-testid="owner-confirm-remove"
            @click="remove"
          >
            {{ t('CRM_CONTACT_OWNER.YES') }}
          </button>
          <button
            type="button"
            class="px-1.5 py-0.5 text-xs rounded text-n-slate-11 hover:bg-n-alpha-2"
            @click="isConfirming = false"
          >
            {{ t('CRM_CONTACT_OWNER.CANCEL') }}
          </button>
        </div>
        <div v-else-if="canManage" class="flex flex-wrap items-center gap-2">
          <button
            type="button"
            class="px-2 py-1 text-xs rounded-md bg-n-alpha-2 text-n-slate-12 hover:bg-n-alpha-3"
            data-testid="owner-edit"
            @click="startEdit"
          >
            {{
              owner ? t('CRM_CONTACT_OWNER.CHANGE') : t('CRM_CONTACT_OWNER.SET')
            }}
          </button>
          <button
            v-if="owner"
            type="button"
            class="px-2 py-1 text-xs rounded-md text-n-slate-11 hover:bg-n-alpha-2 hover:text-n-ruby-11"
            data-testid="owner-remove"
            @click="isConfirming = true"
          >
            {{ t('CRM_CONTACT_OWNER.REMOVE') }}
          </button>
        </div>
      </template>
    </template>
  </section>
</template>
