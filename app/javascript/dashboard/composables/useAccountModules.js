import { getCurrentInstance } from 'vue';
import { isAccountModuleOff } from 'dashboard/helper/accountModules';

// isModuleOn(flag) for widgets outside the account routes (reply box,
// conversation header). Reads the store only, so a component mounted without
// a store keeps every module on.
export function useAccountModules() {
  const store = getCurrentInstance()?.proxy?.$store;

  const isModuleOn = flag => {
    const getters = store?.getters;
    if (!getters) return true;
    const account = getters['accounts/getAccount']?.(
      getters.getCurrentAccountId
    );
    return !isAccountModuleOff(account, flag);
  };

  return { isModuleOn };
}
