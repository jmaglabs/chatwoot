<script setup>
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { INPUT_TYPES } from 'dashboard/components-next/taginput/helper/tagInputHelper.js';
import {
  countryName,
  findContactByPhone,
  formatPhone,
  parsePhoneInput,
} from 'dashboard/components-next/NewConversation/helpers/phoneInput';

import TagInput from 'dashboard/components-next/taginput/TagInput.vue';
import Button from 'dashboard/components-next/button/Button.vue';

const props = defineProps({
  contacts: {
    type: Array,
    required: true,
  },
  selectedContact: {
    type: Object,
    default: null,
  },
  showContactsDropdown: {
    type: Boolean,
    required: true,
  },
  isLoading: {
    type: Boolean,
    required: true,
  },
  isCreatingContact: {
    type: Boolean,
    required: true,
  },
  contactId: {
    type: String,
    default: null,
  },
  contactableInboxesList: {
    type: Array,
    default: () => [],
  },
  showInboxesDropdown: {
    type: Boolean,
    required: true,
  },
  hasErrors: {
    type: Boolean,
    default: false,
  },
});

const emit = defineEmits([
  'searchContacts',
  'setSelectedContact',
  'clearSelectedContact',
  'updateDropdown',
]);

const i18nPrefix = 'COMPOSE_NEW_CONVERSATION.FORM.CONTACT_SELECTOR';
const { t, locale } = useI18n();

const typedText = ref('');
const typedPhone = computed(() => parsePhoneInput(typedText.value));

const labelFor = ({ name, email, phoneNumber }, preferPhone = false) => {
  const phone = formatPhone(phoneNumber);
  // A contact created from a number has the number as its name
  if (phoneNumber && name === phoneNumber) return phone;
  const detail = preferPhone ? phone || email : email || phone;
  return detail ? `${name} (${detail})` : name || '';
};

const contactsList = computed(() => {
  return props.contacts?.map(({ name, id, thumbnail, email, ...rest }) => ({
    id,
    label: labelFor({ name, email, ...rest }, Boolean(typedPhone.value)),
    value: id,
    thumbnail: { name, src: thumbnail },
    ...rest,
    name,
    email,
    action: 'contact',
  }));
});

const contactWithTypedPhone = computed(
  () =>
    typedPhone.value?.e164 &&
    findContactByPhone(contactsList.value, typedPhone.value.e164)
);

// Without the "+", the country of a number may be a guess: the option says it.
const buildPhoneItem = phoneNumber => ({
  label: typedPhone.value.foreignE164
    ? t(`${i18nPrefix}.SEND_TO_NEW_NUMBER_OF_COUNTRY`, {
        phoneNumber: formatPhone(phoneNumber),
        country: countryName(phoneNumber, locale?.value),
      })
    : t(`${i18nPrefix}.SEND_TO_NEW_NUMBER`, {
        phoneNumber: formatPhone(phoneNumber),
      }),
  value: phoneNumber,
  icon: 'i-lucide-user-plus',
  action: 'create',
});

const newPhoneItem = computed(() => {
  const phoneNumber = typedPhone.value?.e164;
  return phoneNumber && !contactWithTypedPhone.value
    ? buildPhoneItem(phoneNumber)
    : null;
});

const foreignPhoneItem = computed(() => {
  const phoneNumber = typedPhone.value?.foreignE164;
  return phoneNumber && !findContactByPhone(contactsList.value, phoneNumber)
    ? buildPhoneItem(phoneNumber)
    : null;
});

const menuItems = computed(() =>
  props.isLoading
    ? contactsList.value
    : [
        ...contactsList.value,
        ...[newPhoneItem.value, foreignPhoneItem.value].filter(Boolean),
      ]
);

const isPhoneIncomplete = computed(
  () =>
    Boolean(typedPhone.value) &&
    !typedPhone.value.e164 &&
    !typedPhone.value.foreignE164 &&
    typedPhone.value.digits.length > 1 &&
    !props.isLoading &&
    !contactsList.value.length
);

const selectedContactLabel = computed(() =>
  labelFor(props.selectedContact || {})
);

const errorClass = computed(() => {
  return props.hasErrors
    ? '[&_input]:placeholder:!text-n-ruby-9 [&_input]:dark:placeholder:!text-n-ruby-9'
    : '';
});

const handleInput = value => {
  typedText.value = value;
  // Phones are saved without spaces, dashes and parentheses
  const { e164, digits } = typedPhone.value || {};
  emit('searchContacts', e164?.slice(1) || digits || value);
};

const setSelectedContact = item => {
  // The menu leaves the e-mail or the phone out of the contact it gives back
  const contact = contactsList.value.find(({ id }) => id === item.id);
  emit('setSelectedContact', contact || item);
};

// What was typed goes away only when there is a contact: if creating it fails, the text comes back
// with its options, to correct it or try again.
watch(
  () => props.selectedContact,
  contact => {
    if (contact) typedText.value = '';
  }
);
watch(
  () => props.isCreatingContact,
  isCreating => {
    if (!isCreating && !props.selectedContact && typedText.value) {
      handleInput(typedText.value);
    }
  }
);

// A phone has its own Enter: the server gives back the contact when the number is already saved,
// so there is no need to wait for the search. A number of another country without the "+" is only
// created from the menu.
const handlePhoneKeydown = event => {
  if (!typedPhone.value || !['Enter', ','].includes(event.key)) return;

  event.preventDefault();
  event.stopPropagation();
  if (event.key === 'Enter' && typedPhone.value.e164) {
    setSelectedContact(contactWithTypedPhone.value || newPhoneItem.value);
  }
};
</script>

<template>
  <div class="relative flex-1 px-4 py-3 overflow-y-visible">
    <div class="flex items-baseline w-full gap-3 min-h-7">
      <label class="text-sm font-medium text-n-slate-11 whitespace-nowrap">
        {{ t(`${i18nPrefix}.LABEL`) }}
      </label>

      <div
        v-if="isCreatingContact"
        class="flex items-center gap-1.5 rounded-md bg-n-alpha-2 px-3 py-0.5 min-h-7 min-w-0"
      >
        <span class="min-w-0 text-sm text-n-slate-12 [overflow-wrap:anywhere]">
          {{ t(`${i18nPrefix}.CONTACT_CREATING`) }}
        </span>
      </div>
      <div
        v-else-if="selectedContact"
        class="flex items-center gap-1.5 rounded-md bg-n-alpha-2 py-0.5 min-h-7 min-w-0"
        :class="!contactId ? 'ltr:pl-3 rtl:pr-3 ltr:pr-1 rtl:pl-1' : 'px-3'"
      >
        <!-- Long names and e-mails wrap instead of being cut on narrow screens. -->
        <span
          class="min-w-0 text-sm text-n-slate-12 [overflow-wrap:anywhere]"
          data-test-id="selected-contact-label"
        >
          {{
            isCreatingContact
              ? t(`${i18nPrefix}.CONTACT_CREATING`)
              : selectedContactLabel
          }}
        </span>
        <Button
          v-if="!contactId"
          variant="ghost"
          icon="i-lucide-x"
          color="slate"
          :disabled="contactId"
          size="xs"
          class="shrink-0"
          @click="emit('clearSelectedContact')"
        />
      </div>
      <TagInput
        v-else
        :initial-text="typedText"
        :placeholder="t(`${i18nPrefix}.TAG_INPUT_PLACEHOLDER`)"
        mode="single"
        :menu-items="menuItems"
        :show-dropdown="showContactsDropdown && !isPhoneIncomplete"
        :is-loading="isLoading"
        :disabled="contactableInboxesList?.length > 0 && showInboxesDropdown"
        :allow-create="!typedPhone"
        :type="typedPhone ? INPUT_TYPES.SEARCH : INPUT_TYPES.EMAIL"
        class="flex-1 min-h-7 [&_button]:h-auto [&_button]:min-h-8 [&_button]:text-start [&_button_span]:whitespace-normal [&_button_span]:break-words"
        :class="errorClass"
        focus-on-mount
        @input="handleInput"
        @keydown.capture="handlePhoneKeydown"
        @on-click-outside="emit('updateDropdown', 'contacts', false)"
        @add="setSelectedContact"
        @remove="emit('clearSelectedContact')"
      />
    </div>
    <p
      v-if="isPhoneIncomplete && !selectedContact && !isCreatingContact"
      role="status"
      class="mt-1 mb-0 text-sm text-n-amber-11"
    >
      {{ t(`${i18nPrefix}.INCOMPLETE_NUMBER`) }}
    </p>
  </div>
</template>
