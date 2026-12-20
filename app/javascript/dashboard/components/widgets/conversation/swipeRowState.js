import { ref } from 'vue';

// Only one conversation row can show its swipe actions at a time.
export const openSwipeRowId = ref(null);

export const closeSwipeRows = () => {
  openSwipeRowId.value = null;
};
