<script setup>
import { usePolicy } from 'dashboard/composables/usePolicy';
import CompanySearchInput from 'dashboard/components-next/Companies/CompanySearchInput.vue';
import CompanySortMenu from './components/CompanySortMenu.vue';
import CompanyMoreActions from './components/CompanyMoreActions.vue';

defineProps({
  searchValue: { type: String, default: '' },
  headerTitle: { type: String, required: true },
  activeSort: { type: String, default: 'last_activity_at' },
  activeOrdering: { type: String, default: '' },
});

const emit = defineEmits(['search', 'update:sort', 'create']);

const { can } = usePolicy();
</script>

<template>
  <header class="px-4 sm:px-6">
    <div
      class="flex flex-col sm:flex-row sm:items-center justify-between w-full py-4 gap-3 sm:gap-4"
    >
      <span class="min-w-0 text-xl font-medium break-words text-n-slate-12">
        {{ headerTitle }}
      </span>
      <div class="flex items-center min-w-0 gap-2 sm:gap-4">
        <CompanySearchInput
          :model-value="searchValue"
          :placeholder="$t('COMPANIES.SEARCH_PLACEHOLDER')"
          class="flex-1 min-w-0"
          @update:model-value="emit('search', $event)"
        />
        <div class="flex items-center flex-shrink-0 gap-2">
          <CompanySortMenu
            :active-sort="activeSort"
            :active-ordering="activeOrdering"
            @update:sort="emit('update:sort', $event)"
          />
          <CompanyMoreActions
            v-if="can('contact_edit')"
            @create="emit('create')"
          />
        </div>
      </div>
    </div>
  </header>
</template>
