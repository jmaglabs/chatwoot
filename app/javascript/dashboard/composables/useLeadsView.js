import { computed } from 'vue';
import { useUISettings } from 'dashboard/composables/useUISettings';

// The Leads page as a list or as a board. Each person keeps their own choice.
export function useLeadsView() {
  const { uiSettings, updateUISettings } = useUISettings();

  const isBoard = computed(() => uiSettings.value?.leads_view === 'board');
  const setView = view => updateUISettings({ leads_view: view });

  return { isBoard, setView };
}
