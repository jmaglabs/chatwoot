<script setup>
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import {
  removeFromBlacklist,
  useContactBlacklist,
} from 'dashboard/composables/useContactBlacklist';
import { useLocale } from 'shared/composables/useLocale';

import ContactBlacklistDialog from './ContactBlacklistDialog.vue';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import Switch from 'dashboard/components-next/switch/Switch.vue';

// "Blacklist" mark of the contact: nothing is sent to this person, not even by
// hand. Any member can turn it on; only administrators can turn it off.
const props = defineProps({
  contactId: {
    type: [Number, String],
    default: null,
  },
});

const { t } = useI18n();
const { resolvedLocale } = useLocale();
const { status, isBlacklisted, loadFailed } = useContactBlacklist(
  () => props.contactId
);

const addDialogRef = ref(null);
const removeDialogRef = ref(null);
const isRemoving = ref(false);
const showHelp = ref(false);

const canRemove = computed(() => !!status.value?.can_remove);
const isLocked = computed(
  () => !status.value || (isBlacklisted.value && !canRemove.value)
);

const details = computed(() => {
  if (!isBlacklisted.value) return '';
  const { created_at: createdAt, created_by: author } = status.value;
  const date = new Intl.DateTimeFormat(resolvedLocale.value, {
    dateStyle: 'short',
  }).format(new Date(createdAt));
  return author
    ? t('CONTACT_BLACKLIST.CONTACT.ADDED_BY', { name: author.name, date })
    : t('CONTACT_BLACKLIST.CONTACT.ADDED', { date });
});

const toggle = value => {
  if (isLocked.value || value === isBlacklisted.value) return;
  if (value) addDialogRef.value?.open({ id: props.contactId });
  else removeDialogRef.value?.open();
};

const remove = async () => {
  if (isRemoving.value) return;
  isRemoving.value = true;
  try {
    await removeFromBlacklist(props.contactId);
    removeDialogRef.value?.close();
    useAlert(t('CONTACT_BLACKLIST.REMOVE.SUCCESS'));
  } catch {
    useAlert(t('CONTACT_BLACKLIST.REMOVE.ERROR'));
  } finally {
    isRemoving.value = false;
  }
};
</script>

<template>
  <div
    class="flex flex-col gap-0.5 w-full px-3 py-2"
    :class="{ 'bg-n-ruby-3': isBlacklisted }"
    data-testid="contact-blacklist"
  >
    <div class="flex items-center justify-between gap-3">
      <span
        class="flex items-start min-w-0 gap-2 text-sm font-medium"
        :class="isBlacklisted ? 'text-n-ruby-11' : 'text-n-slate-12'"
      >
        <span class="i-lucide-shield-ban size-4 flex-shrink-0 mt-0.5" />
        <span class="min-w-0 break-words">
          {{ t('CONTACT_BLACKLIST.CONTACT.LABEL') }}
          <button
            type="button"
            class="inline-flex items-center justify-center p-0 align-middle rounded-full size-5 text-n-slate-10 hover:text-n-slate-12"
            :aria-label="t('CONTACT_PANEL.MARK_HELP')"
            :aria-expanded="showHelp"
            data-testid="contact-blacklist-help-toggle"
            @click="showHelp = !showHelp"
          >
            <span class="i-lucide-info size-3.5 flex-shrink-0" />
          </button>
        </span>
      </span>
      <Switch
        class="flex-shrink-0"
        :model-value="isBlacklisted"
        :disabled="isLocked"
        :aria-label="t('CONTACT_BLACKLIST.CONTACT.LABEL')"
        data-testid="contact-blacklist-switch"
        @update:model-value="toggle"
      />
    </div>
    <ul
      v-if="showHelp"
      class="flex flex-col gap-1 p-0 mx-0 my-1 text-xs list-none text-n-slate-11"
      data-testid="contact-blacklist-help"
    >
      <li>{{ t('CONTACT_BLACKLIST.CONTACT.HELP_BLACKLIST') }}</li>
      <li>{{ t('CONTACT_BLACKLIST.CONTACT.HELP_NO_AUTOMATED') }}</li>
      <li>{{ t('CONTACT_BLACKLIST.CONTACT.HELP_BLOCK') }}</li>
    </ul>
    <p
      v-if="loadFailed && !status"
      class="mb-0 text-xs text-n-ruby-11"
      data-testid="contact-blacklist-error"
    >
      {{ t('CONTACT_BLACKLIST.CONTACT.LOAD_ERROR') }}
    </p>
    <template v-if="isBlacklisted">
      <p
        class="mb-0 text-xs text-n-ruby-11"
        data-testid="contact-blacklist-details"
      >
        {{ details }}
      </p>
      <p
        v-if="status.reason"
        class="mb-0 text-xs break-words text-n-slate-12"
        data-testid="contact-blacklist-reason"
      >
        {{ t('CONTACT_BLACKLIST.CONTACT.REASON', { reason: status.reason }) }}
      </p>
      <p
        v-if="status.same_person_as"
        class="mb-0 text-xs break-words text-n-slate-11"
        data-testid="contact-blacklist-same-person"
      >
        {{
          t('CONTACT_BLACKLIST.CONTACT.SAME_PERSON', {
            name: status.same_person_as.name || t('CONTACT_BLACKLIST.UNNAMED'),
          })
        }}
      </p>
      <p
        v-if="!canRemove"
        class="mb-0 text-xs text-n-slate-11"
        data-testid="contact-blacklist-admin-only"
      >
        {{ t('CONTACT_BLACKLIST.CONTACT.ADMIN_ONLY') }}
      </p>
    </template>
    <ContactBlacklistDialog ref="addDialogRef" />
    <Dialog
      ref="removeDialogRef"
      width="md"
      :title="t('CONTACT_BLACKLIST.REMOVE.TITLE')"
      :description="t('CONTACT_BLACKLIST.REMOVE.DESCRIPTION')"
      :confirm-button-label="t('CONTACT_BLACKLIST.REMOVE.CONFIRM')"
      :is-loading="isRemoving"
      @confirm="remove"
    />
  </div>
</template>
