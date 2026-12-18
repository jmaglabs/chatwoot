import { ref } from 'vue';
import CrmReplySuggestionAPI from 'dashboard/api/crmReplySuggestion';

// Availability depends on the conversation (it uses the provider of its own AI
// agent). It is shared by every reply box of that conversation and checked
// again after a few minutes, so setting up the AI shows the button soon.
const AVAILABILITY_TTL_MS = 5 * 60 * 1000;
const MAX_CONVERSATIONS = 200;
const availabilityByConversation = new Map();

export const resetCrmReplySuggestionCache = () => {
  availabilityByConversation.clear();
};

const cacheKey = (accountId, conversationId) =>
  `${accountId}:${conversationId}`;

const cachedAvailability = key => {
  const entry = availabilityByConversation.get(key);
  if (!entry || Date.now() - entry.at > AVAILABILITY_TTL_MS) return null;
  return entry.promise;
};

const fetchAvailability = (key, conversationId) => {
  const promise = CrmReplySuggestionAPI.getAvailability(conversationId)
    .then(({ data }) => Boolean(data?.available))
    .catch(() => {
      availabilityByConversation.delete(key);
      return false;
    });
  if (availabilityByConversation.size >= MAX_CONVERSATIONS) {
    resetCrmReplySuggestionCache();
  }
  availabilityByConversation.set(key, { promise, at: Date.now() });
  return promise;
};

// Reason code of a failed suggestion (blocked reason or error code).
export const suggestionErrorReason = error =>
  error?.response?.data?.reason || 'failed';

export function useCrmReplySuggestion(accountIdRef, conversationIdRef) {
  const isAvailable = ref(false);

  const currentKey = () =>
    accountIdRef.value && conversationIdRef.value
      ? cacheKey(accountIdRef.value, conversationIdRef.value)
      : '';

  const loadAvailability = async () => {
    const key = currentKey();
    if (!key) {
      isAvailable.value = false;
      return false;
    }
    const available = await (cachedAvailability(key) ||
      fetchAvailability(key, conversationIdRef.value));
    if (currentKey() === key) isAvailable.value = available;
    return available;
  };

  // Returns the draft text; throws the request error otherwise. A blocked
  // answer forgets the cached availability, so the next check asks again.
  const suggest = async conversationId => {
    try {
      const { data } = await CrmReplySuggestionAPI.suggest(conversationId);
      return data?.content || '';
    } catch (error) {
      if (error?.response?.data?.error === 'blocked') {
        availabilityByConversation.delete(
          cacheKey(accountIdRef.value, conversationId)
        );
      }
      throw error;
    }
  };

  return { isAvailable, loadAvailability, suggest };
}
