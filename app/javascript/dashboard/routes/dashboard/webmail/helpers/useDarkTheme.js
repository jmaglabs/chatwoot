import { ref } from 'vue';
import { useMutationObserver } from '@vueuse/core';

// True while the dashboard is in dark mode (themeHelper toggles `dark` on
// <body>); follows theme changes without a reload.
export const useDarkTheme = () => {
  const isDark = ref(document.body.classList.contains('dark'));
  useMutationObserver(
    document.body,
    () => {
      isDark.value = document.body.classList.contains('dark');
    },
    { attributes: true, attributeFilter: ['class'] }
  );
  return isDark;
};
