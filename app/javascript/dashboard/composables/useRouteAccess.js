import { useRouter } from 'vue-router';
import { useAccount } from 'dashboard/composables/useAccount';
import { usePolicy } from 'dashboard/composables/usePolicy';
import { requiredSystem } from 'dashboard/helper/systems';

// Whether the person may open a page, by the rule the sidebar uses: the
// feature, the permissions, the kind of installation and the system of the
// route. For a link that must not show to who would only be sent back.
export function useRouteAccess() {
  const router = useRouter();
  const { accountScopedRoute } = useAccount();
  const { shouldShow } = usePolicy();

  const opens = location => {
    if (!router.hasRoute(location.name)) return false;
    const target = router.resolve(location);
    const { meta = {} } = target;
    return shouldShow(
      meta.featureFlag || '',
      meta.permissions || [],
      meta.installationTypes || [],
      requiredSystem(target)
    );
  };

  // The address of a page of the account, or null for who cannot open it.
  const wayTo = (name, query = {}, params = {}) => {
    const location = accountScopedRoute(name, params, query);
    return opens(location) ? location : null;
  };

  return { opens, wayTo };
}
