import { computed, shallowRef } from 'vue';

// Native dialogs opened with showModal(), oldest first. The browser blocks
// everything outside the top one, so what must stay clickable goes inside it.
const openDialogs = shallowRef([]);

const unregisterDialog = element => {
  openDialogs.value = openDialogs.value.filter(dialog => dialog !== element);
};

const registerDialog = element => {
  if (!element || openDialogs.value.includes(element)) return;
  openDialogs.value = [...openDialogs.value, element];
};

export const useOpenDialogs = () => ({
  topDialog: computed(() => openDialogs.value.at(-1) ?? null),
  registerDialog,
  unregisterDialog,
});
