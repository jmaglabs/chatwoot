import { useAccount } from 'dashboard/composables/useAccount';
import { useRouteAccess } from 'dashboard/components-next/sidebar/provider';
import { SCREEN_TABS } from 'dashboard/helper/screenTabs';

// The tabs of a group this person and account may open, with their links.
export function useScreenTabs() {
  const { accountScopedRoute } = useAccount();
  const { isAllowed } = useRouteAccess();

  const tabsOf = group =>
    SCREEN_TABS[group]
      .map(tab => ({ ...tab, to: accountScopedRoute(tab.route) }))
      .filter(({ to }) => isAllowed(to));

  return { tabsOf };
}
