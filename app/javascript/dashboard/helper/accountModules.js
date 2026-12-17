// Fork modules turned on or off per account in Super Admin (featureFlags.js
// ACCOUNT_MODULE_FLAGS). An off module is hidden from the sidebar and the nav
// hubs (usePolicy.shouldShow) and its routes show "module not available"
// (Dashboard.vue). Turning it off deletes nothing.
import { ACCOUNT_MODULE_FLAGS } from 'dashboard/featureFlags';

export const isAccountModuleFlag = flag => ACCOUNT_MODULE_FLAGS.includes(flag);

// Off only once the account is loaded, so nothing disappears while it loads.
export const isAccountModuleOff = (account, flag) =>
  isAccountModuleFlag(flag) &&
  Boolean(account?.id) &&
  !account.features?.[flag];

// The module flag of the deepest matched route that is off, or null.
export const unavailableRouteModule = (account, matchedRoutes = []) => {
  const flags = matchedRoutes.map(route => route.meta?.featureFlag);
  return (
    flags.reverse().find(flag => isAccountModuleOff(account, flag)) || null
  );
};
