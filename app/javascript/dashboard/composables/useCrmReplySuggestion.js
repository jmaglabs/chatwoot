import { ref } from 'vue';
import CrmReplySuggestionAPI from 'dashboard/api/crmReplySuggestion';

// Availability is shared by every reply box of the account and checked again
// after a few minutes, so turning the CRM AI on shows the button soon.
const AVAILABILITY_TTL_MS = 5 * 60 * 1000;
const availabilityByAccount = new Map();

export const resetCrmReplySuggestionCache = () => {
  availabilityByAccount.clear();
};

const cachedAvailability = accountId => {
  const entry = availabilityByAccount.get(accountId);
  if (!entry || Date.now() - entry.at > AVAILABILITY_TTL_MS) return null;
  return entry.promise;
};

const fetchAvailability = accountId => {
  const promise = CrmReplySuggestionAPI.getAvailability()
    .then(({ data }) => Boolean(data?.available))
    .catch(() => {
      availabilityByAccount.delete(accountId);
      return false;
    });
  availabilityByAccount.set(accountId, { promise, at: Date.now() });
  return promise;
};

// Reason code of a failed suggestion (blocked reason or error code).
export const suggestionErrorReason = error =>
  error?.response?.data?.reason || 'failed';

export function useCrmReplySuggestion(accountIdRef) {
  const isAvailable = ref(false);

  const loadAvailability = async () => {
    const accountId = accountIdRef.value;
    if (!accountId) {
      isAvailable.value = false;
      return false;
    }
    const available = await (cachedAvailability(accountId) ||
      fetchAvailability(accountId));
    if (accountIdRef.value === accountId) isAvailable.value = available;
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
        availabilityByAccount.delete(accountIdRef.value);
      }
      throw error;
    }
  };

  return { isAvailable, loadAvailability, suggest };
}
