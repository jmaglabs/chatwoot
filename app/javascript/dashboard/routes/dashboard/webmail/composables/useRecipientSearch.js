import { ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { debounce } from '@chatwoot/utils';
import { useAlert } from 'dashboard/composables';
import { createContactSearcher } from 'dashboard/components-next/NewConversation/helpers/composeConversationHelper';

const MIN_QUERY_LENGTH = 2;

// Contact autocomplete shared by the To, Cc and Bcc fields: one search at a
// time, shown under the field that is being typed in. Unknown addresses are
// still accepted by the fields and become contacts when the email is sent.
export const useRecipientSearch = () => {
  const { t } = useI18n();
  const searchContacts = createContactSearcher();
  const contacts = ref([]);
  const isSearching = ref(false);
  const activeField = ref(null);

  const closeDropdown = field => {
    if (activeField.value === field) activeField.value = null;
  };

  const onSearch = debounce(
    async (field, query) => {
      const text = typeof query === 'string' ? query.trim() : '';
      activeField.value = text.length >= MIN_QUERY_LENGTH ? field : null;
      if (!activeField.value) return;

      isSearching.value = true;
      try {
        const results = await searchContacts(text);
        // null: a newer search replaced this one.
        if (results === null) return;
        contacts.value = results.filter(contact => contact.email);
        isSearching.value = false;
      } catch (error) {
        isSearching.value = false;
        useAlert(t('WEBMAIL.COMPOSER.CONTACT_SEARCH_ERROR'));
      }
    },
    400,
    false
  );

  return { contacts, isSearching, activeField, onSearch, closeDropdown };
};
