<script setup>
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useDebounceFn } from '@vueuse/core';
import SharedAttachmentsAPI from 'dashboard/api/sharedAttachments';
import Avatar from 'dashboard/components-next/avatar/Avatar.vue';
import Button from 'dashboard/components-next/button/Button.vue';
import Checkbox from 'dashboard/components-next/checkbox/Checkbox.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import { createContactSearcher } from 'dashboard/components-next/NewConversation/helpers/composeConversationHelper';
import ShareCard from './ShareCard.vue';
import ShareDialog from './ShareDialog.vue';
import { useShareModal } from './useShareModal';
import { MAX_CONTACTS } from './helpers';

// Sends contacts that already exist in the account. Name and phone go by
// default; email and company only when the agent marks them.
const props = defineProps({
  conversationId: {
    type: Number,
    required: true,
  },
});

const { t } = useI18n();
const {
  dialogRef,
  isLoading,
  isSending,
  status,
  blockedMessage,
  canSend,
  open: openDialog,
  close,
  send: sendRequest,
} = useShareModal(props, 'contact');

const searchContacts = createContactSearcher();
const query = ref('');
const results = ref([]);
const searchState = ref('idle'); // idle, searching, done, error
const selected = ref([]);
const includeEmail = ref(false);
const includeCompany = ref(false);

const reset = () => {
  query.value = '';
  results.value = [];
  searchState.value = 'idle';
  selected.value = [];
  includeEmail.value = false;
  includeCompany.value = false;
  searchContacts('');
};

const open = () => {
  reset();
  return openDialog();
};

const runSearch = useDebounceFn(async text => {
  if (text !== query.value) return;
  try {
    const contacts = await searchContacts(text, { reachableOnly: false });
    // null: a newer search took its place.
    if (!contacts || text !== query.value) return;
    results.value = contacts;
    searchState.value = 'done';
  } catch {
    if (text === query.value) searchState.value = 'error';
  }
}, 300);

const onSearch = value => {
  query.value = value;
  results.value = [];
  const hasText = value.trim().length >= 2;
  searchState.value = hasText ? 'searching' : 'idle';
  if (hasText) runSearch(value);
};

const isFull = computed(() => selected.value.length >= MAX_CONTACTS);
const isSelected = contact =>
  selected.value.some(({ id }) => id === contact.id);
const displayName = contact =>
  contact.name?.trim() || contact.phoneNumber || '';
const companyOf = contact => contact.additionalAttributes?.companyName;
const isDisabled = contact =>
  !contact.phoneNumber || (isFull.value && !isSelected(contact));

const remove = contact => {
  selected.value = selected.value.filter(({ id }) => id !== contact.id);
};
const toggle = contact => {
  if (isSelected(contact)) remove(contact);
  else if (!isDisabled(contact)) selected.value = [...selected.value, contact];
};

// An option that would change nothing, or that the channel has no place for, is
// not shown.
const accepts = extra => !!status.value.contact_extras?.includes(extra);
const hasEmail = computed(
  () => accepts('email') && selected.value.some(({ email }) => email)
);
const hasCompany = computed(
  () => accepts('company') && selected.value.some(companyOf)
);

const previewLines = contact =>
  [
    contact.phoneNumber,
    includeEmail.value && contact.email,
    includeCompany.value && companyOf(contact),
  ].filter(Boolean);

const searchMessage = computed(() => {
  if (searchState.value === 'searching')
    return t('SHARE_IN_CHAT.CONTACT_MODAL.SEARCHING');
  if (searchState.value === 'error')
    return t('SHARE_IN_CHAT.CONTACT_MODAL.SEARCH_ERROR');
  if (searchState.value === 'done')
    return results.value.length
      ? ''
      : t('SHARE_IN_CHAT.CONTACT_MODAL.NO_RESULTS');
  return selected.value.length
    ? ''
    : t('SHARE_IN_CHAT.CONTACT_MODAL.SEARCH_HINT');
});

const send = () => {
  if (!canSend.value || !selected.value.length) return;
  sendRequest(
    () =>
      SharedAttachmentsAPI.sendContacts(props.conversationId, {
        contactIds: selected.value.map(({ id }) => id),
        includeEmail: includeEmail.value && hasEmail.value,
        includeCompany: includeCompany.value && hasCompany.value,
      }),
    t('SHARE_IN_CHAT.CONTACT_MODAL.SUCCESS', selected.value.length)
  );
};

const labelClass = 'text-heading-3 text-n-slate-12';

defineExpose({ open, close });
</script>

<template>
  <ShareDialog
    ref="dialogRef"
    :title="t('SHARE_IN_CHAT.CONTACT_MODAL.TITLE')"
    :is-loading="isLoading"
    :is-sending="isSending"
    :can-reply="status.can_reply"
    :can-send="canSend && !!selected.length"
    :blocked-message="blockedMessage"
    @confirm="send"
    @close="reset"
  >
    <div class="flex flex-col gap-1 min-w-0">
      <label :class="labelClass" for="share-contact-search">
        {{ t('SHARE_IN_CHAT.CONTACT_MODAL.SEARCH') }}
      </label>
      <Input
        id="share-contact-search"
        :model-value="query"
        type="search"
        autocomplete="off"
        :placeholder="t('SHARE_IN_CHAT.CONTACT_MODAL.SEARCH_PLACEHOLDER')"
        data-test-id="contact-search"
        @update:model-value="onSearch"
        @keydown.enter.prevent
      />
      <p
        v-if="searchMessage"
        class="mt-1 mb-0 text-sm text-n-slate-11"
        role="status"
        data-test-id="contact-search-message"
      >
        {{ searchMessage }}
      </p>
      <ul
        v-if="results.length"
        class="flex flex-col gap-0.5 p-1 m-0 mt-1 overflow-y-auto list-none border rounded-xl max-h-52 border-n-weak"
      >
        <li v-for="contact in results" :key="contact.id" class="min-w-0">
          <button
            type="button"
            class="flex items-center w-full min-w-0 gap-3 px-2 py-2 rounded-lg text-start hover:enabled:bg-n-alpha-2 focus-visible:bg-n-alpha-2 disabled:cursor-not-allowed"
            :class="{ 'bg-n-alpha-2': isSelected(contact) }"
            :disabled="isDisabled(contact)"
            :aria-pressed="isSelected(contact)"
            data-test-id="contact-result"
            @click="toggle(contact)"
          >
            <Avatar
              :src="contact.thumbnail"
              :name="displayName(contact)"
              :size="32"
              rounded-full
              hide-offline-status
              :class="{ 'opacity-50': isDisabled(contact) }"
            />
            <span class="flex flex-col flex-1 min-w-0">
              <span
                class="text-sm truncate"
                :class="
                  isDisabled(contact) ? 'text-n-slate-11' : 'text-n-slate-12'
                "
              >
                {{ displayName(contact) }}
              </span>
              <span class="text-xs truncate text-n-slate-11">
                {{
                  contact.phoneNumber ||
                  t('SHARE_IN_CHAT.CONTACT_MODAL.NO_PHONE')
                }}
              </span>
            </span>
            <span
              v-if="isSelected(contact)"
              class="i-lucide-check size-4 shrink-0 text-n-brand"
              aria-hidden="true"
            />
          </button>
        </li>
      </ul>
      <p v-if="isFull" class="mt-1 mb-0 text-xs text-n-slate-11">
        {{ t('SHARE_IN_CHAT.CONTACT_MODAL.LIMIT', { max: MAX_CONTACTS }) }}
      </p>
    </div>

    <template v-if="selected.length">
      <div v-if="hasEmail || hasCompany" class="flex flex-col gap-1">
        <span :class="labelClass">
          {{ t('SHARE_IN_CHAT.CONTACT_MODAL.INCLUDE') }}
        </span>
        <div class="flex flex-wrap gap-x-5">
          <label
            v-if="hasEmail"
            class="flex items-center gap-2 py-1.5 mb-0 text-sm cursor-pointer text-n-slate-12"
          >
            <Checkbox v-model="includeEmail" data-test-id="contact-email" />
            {{ t('SHARE_IN_CHAT.CONTACT_MODAL.INCLUDE_EMAIL') }}
          </label>
          <label
            v-if="hasCompany"
            class="flex items-center gap-2 py-1.5 mb-0 text-sm cursor-pointer text-n-slate-12"
          >
            <Checkbox v-model="includeCompany" data-test-id="contact-company" />
            {{ t('SHARE_IN_CHAT.CONTACT_MODAL.INCLUDE_COMPANY') }}
          </label>
        </div>
        <p class="mb-0 text-xs text-n-slate-11">
          {{ t('SHARE_IN_CHAT.CONTACT_MODAL.PRIVACY') }}
        </p>
      </div>

      <div class="flex flex-col gap-2 min-w-0">
        <div class="flex flex-wrap items-baseline justify-between gap-x-3">
          <span :class="labelClass">
            {{ t('SHARE_IN_CHAT.CONTACT_MODAL.PREVIEW') }}
          </span>
          <span class="text-xs text-n-slate-11">
            {{
              t('SHARE_IN_CHAT.CONTACT_MODAL.SELECTED', {
                count: selected.length,
                max: MAX_CONTACTS,
              })
            }}
          </span>
        </div>
        <div
          v-for="contact in selected"
          :key="contact.id"
          class="relative min-w-0"
        >
          <ShareCard
            icon="i-lucide-user"
            class="pe-11"
            :title="displayName(contact)"
            :lines="previewLines(contact)"
          />
          <Button
            type="button"
            icon="i-lucide-x"
            slate
            ghost
            sm
            class="!absolute top-2 end-2"
            :aria-label="
              t('SHARE_IN_CHAT.CONTACT_MODAL.REMOVE', {
                name: displayName(contact),
              })
            "
            data-test-id="contact-remove"
            @click="remove(contact)"
          />
        </div>
        <p v-if="selected.length > 1" class="mb-0 text-xs text-n-slate-11">
          {{ t('SHARE_IN_CHAT.CONTACT_MODAL.ONE_PER_MESSAGE') }}
        </p>
      </div>
    </template>
  </ShareDialog>
</template>
