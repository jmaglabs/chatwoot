import { computed, reactive, ref, toValue, watch } from 'vue';
import ContactBlacklistAPI from 'dashboard/api/contactBlacklist';

// Shared by every open part of the screen (reply box, contact panel, contact
// page), so the reply box locks the moment someone is put in the blacklist.
const statuses = reactive({});
const requests = {};

const save = (contactId, status) => {
  statuses[contactId] = status;
  return status;
};

const refresh = contactId => {
  requests[contactId] ??= ContactBlacklistAPI.getContact(contactId)
    .then(({ data }) => save(contactId, data))
    .finally(() => delete requests[contactId]);
  return requests[contactId];
};

// For when the server refuses something: the status on screen may be old.
export const recheckBlacklist = async contactId => {
  if (!contactId) return;
  try {
    await refresh(contactId);
  } catch {
    // The server already refused; the screen just keeps what it had.
  }
};

// What the screen already knows, without asking the server: for parts that
// repeat many times, such as each message.
export const isKnownBlacklisted = contactId =>
  !!statuses[contactId]?.blacklisted;

export const addToBlacklist = async (contactId, reason) => {
  const { data } = await ContactBlacklistAPI.addContact(contactId, reason);
  return save(contactId, data);
};

export const removeFromBlacklist = async contactId => {
  const { data } = await ContactBlacklistAPI.removeContact(contactId);
  return save(contactId, data);
};

/**
 * Whether a contact is in the blacklist. The server is the one that blocks:
 * until the answer comes (or if it fails) the screen behaves as usual.
 * @param {import('vue').MaybeRefOrGetter<number|string|null>} contactId
 */
export const useContactBlacklist = contactId => {
  const loadFailed = ref(false);
  const status = computed(() => statuses[toValue(contactId)] || null);
  const isBlacklisted = computed(() => !!status.value?.blacklisted);

  watch(
    () => toValue(contactId),
    async id => {
      loadFailed.value = false;
      if (!id) return;
      try {
        await refresh(id);
      } catch {
        if (id === toValue(contactId)) loadFailed.value = true;
      }
    },
    { immediate: true }
  );

  return { status, isBlacklisted, loadFailed };
};
