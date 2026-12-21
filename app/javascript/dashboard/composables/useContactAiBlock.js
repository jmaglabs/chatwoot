import { computed, reactive, ref, toValue, watch } from 'vue';
import ContactAiBlockAPI from 'dashboard/api/contactAiBlock';

// Shared by every open part of the screen (switch and tags of the marks), so
// the tag shows the moment someone turns "Bloquear IA" on.
const statuses = reactive({});
const requests = {};

const save = (contactId, status) => {
  statuses[contactId] = status;
  return status;
};

const refresh = contactId => {
  requests[contactId] ??= ContactAiBlockAPI.get(contactId)
    .then(({ data }) => save(contactId, data))
    .finally(() => delete requests[contactId]);
  return requests[contactId];
};

export const setContactAiBlock = async (contactId, blocked) => {
  const { data } = await (blocked
    ? ContactAiBlockAPI.block(contactId)
    : ContactAiBlockAPI.unblock(contactId));
  return save(contactId, data);
};

/**
 * Whether the AI is blocked for a contact. Until the answer comes (or if it
 * fails) the screen shows the AI as allowed; the server is the one that blocks.
 * @param {import('vue').MaybeRefOrGetter<number|string|null>} contactId
 */
export const useContactAiBlock = contactId => {
  const loadFailed = ref(false);
  const status = computed(() => statuses[toValue(contactId)] || null);
  const isAiBlocked = computed(() => !!status.value?.ai_blocked);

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

  return { status, isAiBlocked, loadFailed };
};
