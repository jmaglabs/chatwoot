<script setup>
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useDebounceFn } from '@vueuse/core';
import { useAlert } from 'dashboard/composables';
import { addToBlacklist } from 'dashboard/composables/useContactBlacklist';
import { createContactSearcher } from 'dashboard/components-next/NewConversation/helpers/composeConversationHelper';

import Avatar from 'dashboard/components-next/avatar/Avatar.vue';
import Button from 'dashboard/components-next/button/Button.vue';
import CompanySearchInput from 'dashboard/components-next/Companies/CompanySearchInput.vue';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import TextArea from 'dashboard/components-next/textarea/TextArea.vue';

// Puts a contact in the blacklist, with an optional reason. Opened without a
// contact (the "Blacklist" page), it asks for one first.
const emit = defineEmits(['added']);

const REASON_LIMIT = 500; // ContactBlacklistEntry::REASON_LIMIT
const MIN_SEARCH = 2;

const { t } = useI18n();
const searchContacts = createContactSearcher();

const dialogRef = ref(null);
const contact = ref(null);
const isPicking = ref(false);
const reason = ref('');
const isSaving = ref(false);
const query = ref('');
const results = ref(null);
const searchFailed = ref(false);

const title = computed(() =>
  isPicking.value
    ? t('CONTACT_BLACKLIST.ADD.TITLE')
    : t('CONTACT_BLACKLIST.ADD.CONFIRM_TITLE')
);

const describe = ({ phoneNumber, email }) =>
  [phoneNumber, email].filter(Boolean).join(' · ');

const runSearch = useDebounceFn(async () => {
  const text = query.value.trim();
  if (text.length < MIN_SEARCH) return;
  searchFailed.value = false;
  try {
    const found = await searchContacts(text, {
      reachableOnly: false,
    });
    // null: a newer search took the place of this one.
    if (found && text === query.value.trim()) results.value = found;
  } catch {
    searchFailed.value = true;
  }
}, 300);

const search = value => {
  query.value = value;
  results.value = null;
  runSearch();
};

const open = (selected = null) => {
  contact.value = selected;
  isPicking.value = !selected;
  reason.value = '';
  query.value = '';
  results.value = null;
  searchFailed.value = false;
  dialogRef.value?.open();
};

const confirm = async () => {
  if (isSaving.value || !contact.value) return;
  isSaving.value = true;
  try {
    await addToBlacklist(contact.value.id, reason.value.trim());
    dialogRef.value?.close();
    useAlert(t('CONTACT_BLACKLIST.ADD.SUCCESS'));
    emit('added', contact.value.id);
  } catch {
    useAlert(t('CONTACT_BLACKLIST.ADD.ERROR'));
  } finally {
    isSaving.value = false;
  }
};

defineExpose({ open });
</script>

<template>
  <Dialog
    ref="dialogRef"
    type="alert"
    width="md"
    overflow-y-auto
    :title="title"
    :confirm-button-label="t('CONTACT_BLACKLIST.ADD.CONFIRM')"
    :disable-confirm-button="!contact"
    :is-loading="isSaving"
    @confirm="confirm"
  >
    <div class="flex flex-col min-w-0 gap-4">
      <div v-if="!contact" class="flex flex-col min-w-0 gap-2">
        <CompanySearchInput
          :model-value="query"
          :placeholder="t('CONTACT_BLACKLIST.ADD.SEARCH')"
          class="!w-full"
          @update:model-value="search"
        />
        <p v-if="searchFailed" role="alert" class="mb-0 text-sm text-n-ruby-11">
          {{ t('CONTACT_BLACKLIST.ADD.SEARCH_ERROR') }}
        </p>
        <p
          v-else-if="results && !results.length"
          role="status"
          class="mb-0 text-sm text-n-slate-11"
        >
          {{ t('CONTACT_BLACKLIST.ADD.NO_RESULTS') }}
        </p>
        <ul
          v-else-if="results"
          class="flex flex-col p-0 m-0 overflow-y-auto list-none max-h-56"
        >
          <li v-for="item in results" :key="item.id">
            <button
              type="button"
              class="flex items-center w-full min-w-0 gap-2 p-2 rounded-lg text-start hover:bg-n-alpha-2 focus-visible:bg-n-alpha-2"
              data-testid="blacklist-contact-option"
              @click="contact = item"
            >
              <Avatar
                :src="item.thumbnail || ''"
                :name="item.name || ''"
                :size="28"
                rounded-full
              />
              <span class="flex flex-col min-w-0">
                <span class="text-sm truncate text-n-slate-12">
                  {{ item.name || t('CONTACT_BLACKLIST.UNNAMED') }}
                </span>
                <span class="text-xs truncate text-n-slate-11">
                  {{ describe(item) }}
                </span>
              </span>
            </button>
          </li>
        </ul>
      </div>
      <template v-else>
        <div
          v-if="isPicking"
          class="flex items-center justify-between min-w-0 gap-2"
        >
          <span
            class="min-w-0 text-sm font-medium break-words text-n-slate-12"
            data-testid="blacklist-chosen-contact"
          >
            {{ contact.name || describe(contact) }}
          </span>
          <Button
            :label="t('CONTACT_BLACKLIST.ADD.CHANGE')"
            variant="ghost"
            color="slate"
            size="xs"
            type="button"
            class="flex-shrink-0"
            @click="contact = null"
          />
        </div>
        <ul
          class="flex flex-col gap-2 p-0 m-0 text-sm list-none text-n-slate-11"
        >
          <li class="flex items-start gap-2">
            <span class="i-lucide-ban size-4 flex-shrink-0 mt-0.5" />
            {{ t('CONTACT_BLACKLIST.ADD.STOPS') }}
          </li>
          <li class="flex items-start gap-2">
            <span class="i-lucide-inbox size-4 flex-shrink-0 mt-0.5" />
            {{ t('CONTACT_BLACKLIST.ADD.KEEPS') }}
          </li>
          <li class="flex items-start gap-2">
            <span class="i-lucide-shield size-4 flex-shrink-0 mt-0.5" />
            {{ t('CONTACT_BLACKLIST.ADD.WHO_REMOVES') }}
          </li>
        </ul>
        <TextArea
          v-model="reason"
          :label="t('CONTACT_BLACKLIST.ADD.REASON')"
          :placeholder="t('CONTACT_BLACKLIST.ADD.REASON_PLACEHOLDER')"
          :max-length="REASON_LIMIT"
          show-character-count
        />
      </template>
    </div>
  </Dialog>
</template>
