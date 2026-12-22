<script setup>
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import LgpdAPI from 'dashboard/api/lgpd';
import ContactAPI from 'dashboard/api/contacts';
import { today } from './formatDate';

import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import Select from 'dashboard/components-next/select/Select.vue';
import TextArea from 'dashboard/components-next/textarea/TextArea.vue';

// New or edited request of the data subject. The contact is optional and
// chosen only when the request is created.
const emit = defineEmits(['saved']);

// The rights of Art. 18 of the LGPD, in the order of the law.
const KINDS = [
  'confirmation',
  'access',
  'correction',
  'anonymization',
  'portability',
  'sharing_info',
  'consent_revocation',
];
const STATUSES = ['open', 'in_progress', 'done', 'refused'];
const MAX_NOTES = 1000;
const SEARCH_DELAY = 300;

const { t } = useI18n();

const dialogRef = ref(null);
const editing = ref(null);
const kind = ref('access');
const status = ref('open');
const receivedOn = ref(today());
const notes = ref('');
const contact = ref(null);
const query = ref('');
const results = ref([]);
const isSaving = ref(false);
const error = ref('');
let searchTimer = null;

const kindOptions = computed(() =>
  KINDS.map(value => ({
    value,
    label: t(`LGPD.REQUESTS.KINDS.${value.toUpperCase()}`),
  }))
);
const statusOptions = computed(() =>
  STATUSES.map(value => ({
    value,
    label: t(`LGPD.REQUESTS.STATUSES.${value.toUpperCase()}`),
  }))
);

const open = (request = null) => {
  editing.value = request;
  kind.value = request?.kind || 'access';
  status.value = request?.status || 'open';
  receivedOn.value = request?.received_on || today();
  notes.value = request?.notes || '';
  contact.value = request?.contact || null;
  query.value = '';
  results.value = [];
  error.value = '';
  dialogRef.value?.open();
};

const search = () => {
  clearTimeout(searchTimer);
  const text = query.value.trim();
  if (text.length < 2) {
    results.value = [];
    return;
  }
  searchTimer = setTimeout(async () => {
    try {
      const { data } = await ContactAPI.search(text);
      results.value = (data?.payload || []).slice(0, 5);
    } catch (_) {
      results.value = [];
    }
  }, SEARCH_DELAY);
};

watch(query, search);

const pick = item => {
  contact.value = { id: item.id, name: item.name };
  results.value = [];
  query.value = '';
};

const save = async () => {
  if (isSaving.value) return;
  isSaving.value = true;
  error.value = '';
  const payload = {
    kind: kind.value,
    status: status.value,
    received_on: receivedOn.value,
    notes: notes.value.trim().slice(0, MAX_NOTES),
  };
  try {
    if (editing.value) {
      await LgpdAPI.updateRequest(editing.value.id, payload);
    } else {
      await LgpdAPI.createRequest({
        ...payload,
        contact_id: contact.value?.id,
      });
    }
    dialogRef.value?.close();
    emit('saved');
  } catch (failure) {
    error.value =
      failure?.response?.data?.message || t('LGPD.REQUESTS.SAVE_ERROR');
  } finally {
    isSaving.value = false;
  }
};

defineExpose({ open });
</script>

<template>
  <Dialog
    ref="dialogRef"
    :title="
      editing ? t('LGPD.REQUESTS.EDIT_TITLE') : t('LGPD.REQUESTS.NEW_TITLE')
    "
    :description="t('LGPD.REQUESTS.DIALOG_DESCRIPTION')"
    :confirm-button-label="t('LGPD.REQUESTS.SAVE')"
    :is-loading="isSaving"
    :disable-confirm-button="isSaving || !receivedOn"
    overflow-y-auto
    @confirm="save"
  >
    <div class="flex min-w-0 flex-col gap-4" data-testid="lgpd-request-form">
      <label class="flex min-w-0 flex-col gap-1 text-sm text-n-slate-12">
        {{ t('LGPD.REQUESTS.KIND') }}
        <Select
          v-model="kind"
          data-testid="lgpd-request-kind"
          :options="kindOptions"
          :aria-label="t('LGPD.REQUESTS.KIND')"
          class="max-w-full"
        />
      </label>
      <Input
        v-model="receivedOn"
        type="date"
        data-testid="lgpd-request-received"
        :label="t('LGPD.REQUESTS.RECEIVED_ON')"
        :max="today()"
      />
      <label
        v-if="editing"
        class="flex min-w-0 flex-col gap-1 text-sm text-n-slate-12"
      >
        {{ t('LGPD.REQUESTS.STATUS') }}
        <Select
          v-model="status"
          data-testid="lgpd-request-status"
          :options="statusOptions"
          :aria-label="t('LGPD.REQUESTS.STATUS')"
          class="max-w-full"
        />
      </label>
      <div class="flex min-w-0 flex-col gap-1">
        <span class="text-sm text-n-slate-12">
          {{ t('LGPD.REQUESTS.CONTACT') }}
        </span>
        <div
          v-if="contact"
          class="flex min-w-0 items-center justify-between gap-2 rounded-lg bg-n-alpha-2 px-3 py-2 text-sm text-n-slate-12"
          data-testid="lgpd-request-contact"
        >
          <span class="min-w-0 truncate">{{ contact.name }}</span>
          <button
            v-if="!editing"
            type="button"
            class="shrink-0 text-xs text-n-blue-11"
            @click="contact = null"
          >
            {{ t('LGPD.REQUESTS.CONTACT_CHANGE') }}
          </button>
        </div>
        <template v-else-if="!editing">
          <Input
            v-model="query"
            data-testid="lgpd-request-contact-search"
            autocomplete="off"
            :placeholder="t('LGPD.REQUESTS.CONTACT_PLACEHOLDER')"
          />
          <ul
            v-if="results.length"
            class="m-0 flex flex-col gap-1 p-0"
            data-testid="lgpd-request-contact-results"
          >
            <li v-for="item in results" :key="item.id" class="list-none">
              <button
                type="button"
                class="w-full truncate rounded-md px-2 py-1 text-start text-sm text-n-slate-12 hover:bg-n-alpha-2"
                @click="pick(item)"
              >
                {{ item.name }}
              </button>
            </li>
          </ul>
          <span class="text-xs text-n-slate-11">
            {{ t('LGPD.REQUESTS.CONTACT_HINT') }}
          </span>
        </template>
        <span v-else class="text-sm text-n-slate-11">
          {{ t('LGPD.REQUESTS.NO_CONTACT') }}
        </span>
      </div>
      <TextArea
        v-model="notes"
        data-testid="lgpd-request-notes"
        :label="t('LGPD.REQUESTS.NOTES')"
        :placeholder="t('LGPD.REQUESTS.NOTES_PLACEHOLDER')"
        :max-length="MAX_NOTES"
      />
      <p
        v-if="error"
        role="alert"
        class="m-0 text-sm text-n-ruby-11"
        data-testid="lgpd-request-error"
      >
        {{ error }}
      </p>
    </div>
  </Dialog>
</template>
