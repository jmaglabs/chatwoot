import { computed } from 'vue';
import { useMapGetter } from 'dashboard/composables/store';
import {
  isPendingRuleOn,
  isWaitingToBeTaken,
} from 'dashboard/helper/pendingRule';

// "Conversa nova nasce pendente" of the current account (helper/pendingRule).
export function usePendingRule() {
  const currentAccountId = useMapGetter('getCurrentAccountId');
  const getAccount = useMapGetter('accounts/getAccount');

  const accountSettings = computed(
    () => getAccount.value?.(currentAccountId.value)?.settings
  );
  const isPendingRuleActive = computed(() =>
    isPendingRuleOn(accountSettings.value)
  );
  const waitsToBeTaken = chat =>
    isWaitingToBeTaken(chat, accountSettings.value);

  return { accountSettings, isPendingRuleActive, waitsToBeTaken };
}
