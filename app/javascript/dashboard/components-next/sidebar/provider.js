import { inject, provide, ref, computed } from 'vue';
import { usePolicy } from 'dashboard/composables/usePolicy';
import { useRouter } from 'vue-router';
import { useUISettings } from 'dashboard/composables/useUISettings';
import { requiredSystem } from 'dashboard/helper/systems';

const SidebarControl = Symbol('SidebarControl');

// The rail of the areas is always there; the width a person sets and saves is
// the one of the panel next to it, which folds away under the threshold.
export const RAIL_WIDTH = 96;
const DEFAULT_WIDTH = 216;
// Old defaults of the single menu, saved for whoever expanded it.
const OLD_DEFAULT_WIDTHS = [200, 220];
const MIN_WIDTH = 56;
const COLLAPSED_THRESHOLD = 160;
const MAX_WIDTH = 320;

export function useSidebarResize() {
  const { uiSettings, updateUISettings } = useUISettings();

  const savedWidth = uiSettings.value.sidebar_width;
  const sidebarWidth = ref(
    !savedWidth || OLD_DEFAULT_WIDTHS.includes(savedWidth)
      ? DEFAULT_WIDTH
      : savedWidth
  );
  const isCollapsed = computed(() => sidebarWidth.value < COLLAPSED_THRESHOLD);

  const setSidebarWidth = width => {
    sidebarWidth.value = Math.max(MIN_WIDTH, Math.min(MAX_WIDTH, width));
  };

  const saveWidth = () => {
    updateUISettings({ sidebar_width: sidebarWidth.value });
  };

  const snapToCollapsed = () => {
    sidebarWidth.value = MIN_WIDTH;
    updateUISettings({ sidebar_width: MIN_WIDTH });
  };

  const snapToExpanded = () => {
    sidebarWidth.value = DEFAULT_WIDTH;
    updateUISettings({ sidebar_width: DEFAULT_WIDTH });
  };

  return {
    sidebarWidth,
    isCollapsed,
    setSidebarWidth,
    saveWidth,
    snapToCollapsed,
    snapToExpanded,
    MIN_WIDTH,
    MAX_WIDTH,
    COLLAPSED_THRESHOLD,
    DEFAULT_WIDTH,
  };
}

// Who may open a sidebar target: route meta permissions, feature flag,
// installation type and the system the screen belongs to. Also used by
// Sidebar.vue itself (outside the provided context) to hide a whole section
// when none of its entries is allowed.
export function useRouteAccess() {
  const router = useRouter();
  const { shouldShow } = usePolicy();

  const resolvePath = to => {
    if (to) return router.resolve(to)?.path || '/';
    return '/';
  };

  // Helper to find route definition by name without resolving
  const findRouteByName = name => {
    const routes = router.getRoutes();
    return routes.find(route => route.name === name);
  };

  // Portal links point at portals_index with the real page in
  // params.navigationPath: read the meta of that page instead.
  const resolveMeta = to => {
    if (!to) return {};
    if (to.params?.navigationPath) {
      return findRouteByName(to.params.navigationPath)?.meta ?? {};
    }
    return router.resolve(to)?.meta ?? {};
  };

  const resolvePermissions = to => resolveMeta(to).permissions ?? [];

  const resolveFeatureFlag = to => resolveMeta(to).featureFlag || '';

  // The menu asks this for every entry at every change of screen, so the
  // target is resolved once: its meta and its system come from the same route.
  // A group with no page of its own belongs to no system.
  const isAllowed = to => {
    const route = to ? router.resolve(to) : null;
    const meta = to?.params?.navigationPath
      ? resolveMeta(to)
      : (route?.meta ?? {});

    return shouldShow(
      meta.featureFlag || '',
      meta.permissions ?? [],
      meta.installationTypes || [],
      route ? requiredSystem(route) : null
    );
  };

  return {
    resolvePath,
    resolvePermissions,
    resolveFeatureFlag,
    isAllowed,
  };
}

export function useSidebarContext() {
  const context = inject(SidebarControl, null);
  if (context === null) {
    throw new Error(`Component is missing a parent <Sidebar /> component.`);
  }

  return {
    ...context,
    ...useRouteAccess(),
  };
}

export function provideSidebarContext(context) {
  provide(SidebarControl, context);
}
