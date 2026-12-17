import { computed, onMounted } from 'vue';
import { useMapGetter, useStore } from 'dashboard/composables/store';

// Custom attributes of contacts of the account ({ attribute_key,
// attribute_display_name }), loaded once when missing.
export const useContactAttributes = () => {
  const store = useStore();
  const attributesByModel = useMapGetter('attributes/getAttributesByModel');
  const attributes = computed(
    () => attributesByModel.value('contact_attribute') || []
  );
  onMounted(() => {
    if (!attributes.value.length) store.dispatch('attributes/get');
  });
  return attributes;
};
