<script setup>
import { ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import RecipientsInput from 'dashboard/components-next/NewConversation/components/RecipientsInput.vue';
import Button from 'dashboard/components-next/button/Button.vue';
import { useRecipientSearch } from '../composables/useRecipientSearch';

// To, Cc and Bcc with contact autocomplete. Addresses that are not contacts
// yet are accepted too; the server creates the contact when the email goes.
defineProps({
  toError: { type: String, default: '' },
});

const to = defineModel('to', { type: Array, default: () => [] });
const cc = defineModel('cc', { type: Array, default: () => [] });
const bcc = defineModel('bcc', { type: Array, default: () => [] });

const { t } = useI18n();
const { contacts, isSearching, activeField, onSearch, closeDropdown } =
  useRecipientSearch();

const showBcc = ref(bcc.value.length > 0);

// A draft restored after mount can bring Bcc addresses.
watch(
  () => bcc.value.length,
  count => {
    if (count) showBcc.value = true;
  }
);
</script>

<template>
  <div class="flex flex-col divide-y divide-n-weak">
    <div>
      <RecipientsInput
        v-model="to"
        :label="t('WEBMAIL.COMPOSER.TO')"
        :placeholder="t('WEBMAIL.COMPOSER.TO_PLACEHOLDER')"
        :contacts="contacts"
        :show-dropdown="activeField === 'to'"
        :is-loading="isSearching"
        data-test="recipients-to"
        @input="onSearch('to', $event)"
        @on-click-outside="closeDropdown('to')"
      >
        <Button
          v-if="!showBcc"
          type="button"
          :label="t('WEBMAIL.COMPOSER.SHOW_BCC')"
          :title="t('WEBMAIL.COMPOSER.BCC')"
          variant="ghost"
          color="slate"
          size="sm"
          class="flex-shrink-0"
          data-test="show-bcc"
          @click="showBcc = true"
        />
      </RecipientsInput>
      <p
        v-if="toError"
        class="px-4 pb-2 text-xs text-n-ruby-11"
        role="alert"
        data-test="to-error"
      >
        {{ toError }}
      </p>
    </div>
    <RecipientsInput
      v-model="cc"
      :label="t('WEBMAIL.COMPOSER.CC')"
      :placeholder="t('WEBMAIL.COMPOSER.CC_PLACEHOLDER')"
      :contacts="contacts"
      :show-dropdown="activeField === 'cc'"
      :is-loading="isSearching"
      data-test="recipients-cc"
      @input="onSearch('cc', $event)"
      @on-click-outside="closeDropdown('cc')"
    />
    <RecipientsInput
      v-if="showBcc"
      v-model="bcc"
      :label="t('WEBMAIL.COMPOSER.BCC')"
      :placeholder="t('WEBMAIL.COMPOSER.BCC_PLACEHOLDER')"
      :contacts="contacts"
      :show-dropdown="activeField === 'bcc'"
      :is-loading="isSearching"
      :focus-on-mount="!bcc.length"
      data-test="recipients-bcc"
      @input="onSearch('bcc', $event)"
      @on-click-outside="closeDropdown('bcc')"
    />
  </div>
</template>
