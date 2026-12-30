import { computed, ref, watch } from 'vue';
import { useRoute } from 'vue-router';
import { LocalStorage } from 'shared/helpers/localStorage';
import { LOCAL_STORAGE_KEYS } from 'dashboard/constants/localStorage';
import {
  findAreaOf,
  screenToReopen,
  screensOf,
} from 'dashboard/helper/navigationAreas';
import { useRouteAccess } from './provider';

const STORE = LOCAL_STORAGE_KEYS.SIDEBAR_LAST_SCREENS;

// Which area is open and where each one reopens.
// - areas: [{ name, items, tabs, cards }], hidden ones included, so an address
//   opened directly still shows its area;
// - fixedEntries: the entries outside every area (overview and settings);
// - storageKey: whose last screens these are (account and user).
export function useAreaNavigation({ areas, fixedEntries, storageKey }) {
  const route = useRoute();
  const { resolvePath, isAllowed } = useRouteAccess();

  const fixedEntry = computed(() =>
    fixedEntries.value.find(
      entry =>
        resolvePath(entry.to) === route.path ||
        entry.activeOn.includes(route.name)
    )
  );
  const routeArea = computed(() =>
    fixedEntry.value
      ? undefined
      : findAreaOf(areas.value, route, resolvePath)?.name
  );

  // Screens of no area (the search) keep the panel the person had open.
  const lastArea = ref();
  watch(
    routeArea,
    name => {
      if (name) lastArea.value = name;
    },
    { immediate: true }
  );
  const openArea = computed(() => {
    const name = fixedEntry.value ? undefined : routeArea.value;
    const open = name ?? (fixedEntry.value ? undefined : lastArea.value);
    return areas.value.find(area => area.name === open);
  });

  // An open screen always has a list to go back to, and only what this person
  // may open today counts: a removed team or a lost permission falls out.
  const targets = computed(
    () =>
      new Map(
        areas.value.map(({ name, items, tabs, cards }) => [
          name,
          {
            screens: screensOf(items).filter(({ to }) => to && isAllowed(to)),
            tabs,
            cards,
          },
        ])
      )
  );

  const lastScreens = ref({});
  watch(
    storageKey,
    key => {
      lastScreens.value = LocalStorage.getFromJsonStore(STORE, key) || {};
    },
    { immediate: true }
  );

  watch(
    [routeArea, () => route.path, targets],
    ([name]) => {
      if (!name) return;
      const path = screenToReopen(targets.value.get(name), route, resolvePath);
      if (!path || lastScreens.value[name] === path) return;
      lastScreens.value = { ...lastScreens.value, [name]: path };
      LocalStorage.updateJsonStore(STORE, storageKey.value, lastScreens.value);
    },
    { immediate: true }
  );

  // Where the icon of an area leads: its last screen, or its first one.
  const linkOf = name => {
    const { screens, tabs, cards } = targets.value.get(name);
    const last = lastScreens.value[name];
    const target =
      last &&
      [...screens, ...tabs, ...cards].find(
        ({ to }) => resolvePath(to) === last
      );
    return (target || screens[0])?.to;
  };

  return { fixedEntry, openArea, linkOf };
}
