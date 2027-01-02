import { computed } from 'vue';
import { useRoute } from 'vue-router';
import { useMapGetter } from 'dashboard/composables/store';
import { frontendURL } from 'dashboard/helper/URLHelper';
import {
  SYSTEMS,
  SYSTEM_CHOOSER_ROUTE,
  SYSTEM_ICONS,
  displaySystem,
  lastSystem,
  requiredSystem,
  systemHomePath,
  userSystems,
} from 'dashboard/helper/systems';

// The systems open to the person in the account of the address. The server
// refuses what is not open (AccountSystemGuard); the screens only follow it.
export function useSystems() {
  const user = useMapGetter('getCurrentUser');
  const accountId = useMapGetter('getCurrentAccountId');

  const systems = computed(() => userSystems(user?.value, accountId?.value));

  const hasSystem = name => systems.value.includes(name);
  const hasChat = computed(() => hasSystem(SYSTEMS.CHAT));
  const hasSocial = computed(() => hasSystem(SYSTEMS.SOCIAL));
  const hasLinks = computed(() => hasSystem(SYSTEMS.LINKS));
  const canSwitch = computed(() => systems.value.length > 1);

  // Whether the systems of the person open a resolved route.
  const opens = route => {
    const system = requiredSystem(route);
    return !system || hasSystem(system);
  };

  return {
    systems,
    hasSystem,
    hasChat,
    hasSocial,
    hasLinks,
    canSwitch,
    opens,
  };
}

// The system whose menu is on the screen, and the way to the others.
export function useCurrentSystem() {
  const route = useRoute();
  const user = useMapGetter('getCurrentUser');
  const { systems, hasSystem, canSwitch } = useSystems();

  const accountId = computed(() => route.params?.accountId);

  // The storage of the tab is not reactive: it is read again on every screen.
  const lastUsedSystem = computed(() => {
    const last = route.path && lastSystem(accountId.value, user?.value?.id);
    return hasSystem(last) ? last : null;
  });

  const currentSystem = computed(() =>
    displaySystem(route, systems.value, lastUsedSystem.value)
  );
  const isChatSystem = computed(() => currentSystem.value === SYSTEMS.CHAT);
  const isSocialSystem = computed(() => currentSystem.value === SYSTEMS.SOCIAL);
  const isLinksSystem = computed(() => currentSystem.value === SYSTEMS.LINKS);

  const homeOf = system => frontendURL(systemHomePath(system, accountId.value));

  // One card per system open to the person. Names and descriptions are in
  // ACCOUNT_SYSTEMS of the translations, by the name in capitals.
  const options = computed(() =>
    systems.value.map(name => ({
      name,
      key: name.toUpperCase(),
      icon: SYSTEM_ICONS[name],
      to: homeOf(name),
    }))
  );

  const chooserRoute = computed(() => ({
    name: SYSTEM_CHOOSER_ROUTE,
    params: { accountId: accountId.value },
  }));

  return {
    systems,
    canSwitch,
    currentSystem,
    isChatSystem,
    isSocialSystem,
    isLinksSystem,
    lastUsedSystem,
    options,
    homeOf,
    chooserRoute,
  };
}
