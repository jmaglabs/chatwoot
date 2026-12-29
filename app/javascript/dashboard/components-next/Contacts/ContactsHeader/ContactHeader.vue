<script setup>
import Button from 'dashboard/components-next/button/Button.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import ContactSortMenu from './components/ContactSortMenu.vue';
import ContactMoreActions from './components/ContactMoreActions.vue';
import LeadRulesLink from './components/LeadRulesLink.vue';
import LeadsViewToggle from 'dashboard/components-next/Contacts/Leads/LeadsViewToggle.vue';
import ComposeConversation from 'dashboard/components-next/NewConversation/ComposeConversation.vue';

defineProps({
  searchValue: { type: String, default: '' },
  headerTitle: { type: String, required: true },
  buttonLabel: { type: String, default: '' },
  activeSort: { type: String, default: 'last_activity_at' },
  activeOrdering: { type: String, default: '' },
  isSegmentsView: { type: Boolean, default: false },
  hasActiveFilters: { type: Boolean, default: false },
  isLabelView: { type: Boolean, default: false },
  isLeadsView: { type: Boolean, default: false },
  // The board has its own order, by the last change of situation.
  isBoardView: { type: Boolean, default: false },
});

const emit = defineEmits([
  'search',
  'filter',
  'update:sort',
  'add',
  'import',
  'export',
  'createSegment',
  'deleteSegment',
]);
</script>

<template>
  <header class="px-4 sm:px-6">
    <div
      class="relative flex flex-col sm:flex-row sm:flex-wrap sm:items-center justify-between w-full py-4 gap-3 sm:gap-x-4 sm:gap-y-2"
    >
      <span
        class="min-w-0 text-xl font-medium break-words sm:me-auto text-n-slate-12"
      >
        {{ headerTitle }}
      </span>
      <!-- From `sm` on, the search and the buttons wrap with the title. -->
      <div class="flex items-center flex-col sm:contents gap-3">
        <div
          class="flex items-center gap-2 w-full sm:w-auto sm:grow sm:basis-40 sm:max-w-56"
        >
          <Input
            :model-value="searchValue"
            type="search"
            :placeholder="$t('CONTACTS_LAYOUT.HEADER.SEARCH_PLACEHOLDER')"
            :custom-input-class="[
              'h-8 [&:not(.focus)]:!border-transparent bg-n-alpha-2 dark:bg-n-solid-1 ltr:!pl-8 !py-1 rtl:!pr-8',
            ]"
            class="w-full"
            @input="emit('search', $event.target.value)"
          >
            <template #prefix>
              <Icon
                icon="i-lucide-search"
                class="absolute -translate-y-1/2 pointer-events-none text-n-slate-11 size-4 top-1/2 ltr:left-2 rtl:right-2"
              />
            </template>
          </Input>
        </div>
        <div
          class="relative sm:static flex flex-wrap items-center justify-between sm:justify-start flex-shrink-0 w-full sm:w-auto max-w-full gap-x-4 gap-y-3"
        >
          <div class="flex flex-wrap items-center gap-2">
            <!-- Not the anchor of the panel: from `sm` on, that is the whole header. -->
            <div v-if="!isLabelView">
              <Button
                id="toggleContactsFilterButton"
                :icon="
                  isSegmentsView ? 'i-lucide-pen-line' : 'i-lucide-list-filter'
                "
                color="slate"
                size="sm"
                class="relative w-8"
                variant="ghost"
                @click="emit('filter')"
              >
                <div
                  v-if="hasActiveFilters && !isSegmentsView"
                  class="absolute top-0 right-0 w-2 h-2 rounded-full bg-n-brand"
                />
              </Button>
              <slot name="filter" />
            </div>
            <Button
              v-if="
                hasActiveFilters &&
                !isSegmentsView &&
                !isLabelView &&
                !isLeadsView
              "
              icon="i-lucide-save"
              color="slate"
              size="sm"
              variant="ghost"
              @click="emit('createSegment')"
            />
            <Button
              v-if="isSegmentsView && !isLabelView"
              icon="i-lucide-trash"
              color="slate"
              size="sm"
              variant="ghost"
              @click="emit('deleteSegment')"
            />
            <ContactSortMenu
              v-if="!isBoardView"
              :active-sort="activeSort"
              :active-ordering="activeOrdering"
              :is-leads-view="isLeadsView"
              @update:sort="emit('update:sort', $event)"
            />
            <template v-if="isLeadsView">
              <LeadsViewToggle />
              <LeadRulesLink />
            </template>
            <ContactMoreActions
              v-else
              @add="emit('add')"
              @import="emit('import')"
              @export="emit('export')"
            />
          </div>
          <div class="hidden sm:block w-px h-4 bg-n-strong" />
          <ComposeConversation>
            <template #trigger>
              <Button :label="buttonLabel" size="sm" />
            </template>
          </ComposeConversation>
        </div>
      </div>
    </div>
  </header>
</template>
