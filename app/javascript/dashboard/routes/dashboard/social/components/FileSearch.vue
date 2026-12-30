<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import Input from 'dashboard/components-next/input/Input.vue';
import Select from 'dashboard/components-next/select/Select.vue';

defineProps({
  hasKinds: { type: Boolean, default: true },
});
const search = defineModel('search', { type: String, required: true });
const kind = defineModel('kind', { type: String, required: true });

const { t } = useI18n();

const kinds = computed(() => [
  { value: '', label: t('SOCIAL_MEDIA.LIBRARY.KIND.ALL') },
  { value: 'image', label: t('SOCIAL_MEDIA.LIBRARY.KIND.IMAGE') },
  { value: 'video', label: t('SOCIAL_MEDIA.LIBRARY.KIND.VIDEO') },
]);
</script>

<template>
  <div class="flex flex-wrap items-center gap-3">
    <Input
      v-model="search"
      type="search"
      size="sm"
      class="flex-1 min-w-48 sm:max-w-xs"
      :placeholder="t('SOCIAL_MEDIA.LIBRARY.SEARCH')"
      :aria-label="t('SOCIAL_MEDIA.LIBRARY.SEARCH')"
    />
    <Select
      v-if="hasKinds"
      v-model="kind"
      :options="kinds"
      :aria-label="t('SOCIAL_MEDIA.LIBRARY.KIND.LABEL')"
    />
    <slot />
  </div>
</template>
