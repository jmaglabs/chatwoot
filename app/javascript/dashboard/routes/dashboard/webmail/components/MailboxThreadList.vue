<script setup>
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { vOnClickOutside } from '@vueuse/components';
import Button from 'dashboard/components-next/button/Button.vue';
import Checkbox from 'dashboard/components-next/checkbox/Checkbox.vue';
import DropdownMenu from 'dashboard/components-next/dropdown-menu/DropdownMenu.vue';
import MailboxThreadRow from './MailboxThreadRow.vue';
import MailboxLabelMenu from './MailboxLabelMenu.vue';
import MailboxSyncFooter from './MailboxSyncFooter.vue';
import { usePolicy } from 'dashboard/composables/usePolicy';
import { useMailboxSelection } from '../composables/useMailboxSelection';
import { useMailboxActions } from '../composables/useMailboxActions';
import {
  ACTION_ICONS,
  LABEL_ACTIONS,
  PERSONAL_ACTIONS,
  actionLabelKey,
  folderActions,
  threadRoute,
} from '../helpers/folders';
import {
  buildThreadRow,
  lastPage,
  paginationRange,
} from '../helpers/threadFormat';

const props = defineProps({
  accountId: { type: Number, required: true },
  folder: { type: String, default: null },
  label: { type: String, default: null },
  inboxId: { type: Number, default: null },
  query: { type: String, default: '' },
  threads: { type: Array, default: () => [] },
  meta: {
    type: Object,
    default: () => ({ total: 0, page: 1, perPage: 25 }),
  },
  isLoading: { type: Boolean, default: false },
  hasError: { type: Boolean, default: false },
  // "Todas as contas": rows show which account they belong to.
  showInbox: { type: Boolean, default: false },
  labels: { type: Array, default: () => [] },
  // Accounts whose last IMAP sync shows under the list.
  syncAccounts: { type: Array, default: () => [] },
});

// changed: an action worked, the page refreshes list and counts.
// patch: optimistic change to rows (star toggle).
const emit = defineEmits(['refresh', 'changed', 'patch', 'page']);

const SKELETON_ROWS = 8;

const { t, locale } = useI18n();
const { can } = usePolicy();
const { isRunning, runAction } = useMailboxActions();

const threadList = computed(() => props.threads);
const {
  selectedIds,
  selectedCount,
  allSelected,
  someSelected,
  isSelected,
  toggle,
  toggleAll,
  clear,
} = useMailboxSelection(threadList);

const hasSyncStatus = computed(() =>
  props.syncAccounts.some(account => account?.sync)
);

const labelColors = computed(() =>
  Object.fromEntries(props.labels.map(label => [label.title, label.color]))
);

const rows = computed(() => {
  const now = new Date();
  return props.threads.map(thread => ({
    ...buildThreadRow(thread, {
      folder: props.folder,
      showInbox: props.showInbox,
      locale: locale.value,
      now,
      yesterdayLabel: t('WEBMAIL.LIST.YESTERDAY'),
    }),
    to: threadRoute({
      accountId: props.accountId,
      folder: props.folder,
      label: props.label,
      threadId: thread.id,
      inboxId: props.inboxId,
      page: props.meta.page,
      query: props.query,
    }),
  }));
});

const availableActions = computed(() => {
  const actions = folderActions({ folder: props.folder, label: props.label });
  if (can('conversation_update')) return actions;

  const personal = list =>
    list.filter(action => PERSONAL_ACTIONS.includes(action));
  return { primary: personal(actions.primary), more: personal(actions.more) };
});

// null, 'more' or one of LABEL_ACTIONS (label picker open).
const menuMode = ref(null);

const closeMenu = () => {
  menuMode.value = null;
};

watch(selectedCount, count => {
  if (!count) closeMenu();
});

const moreItems = computed(() =>
  availableActions.value.more.map(action => ({
    label: t(actionLabelKey(action)),
    action,
    value: action,
    icon: ACTION_ICONS[action],
  }))
);

const removableLabels = computed(() => {
  const titles = new Set(
    props.threads
      .filter(thread => isSelected(thread.id))
      .flatMap(thread => thread.labels || [])
  );
  return props.labels.filter(label => titles.has(label.title));
});

const labelMenuOptions = computed(() =>
  menuMode.value === 'remove_labels' ? removableLabels.value : props.labels
);

const run = async (action, labels) => {
  const ids = [...selectedIds.value];
  closeMenu();
  const done = await runAction({ ids, action, labels });
  if (!done) return;
  clear();
  emit('changed', { action, ids });
};

const onMoreAction = ({ action }) => {
  if (LABEL_ACTIONS.includes(action)) {
    menuMode.value = action;
    return;
  }
  run(action);
};

const onLabelPicked = title => run(menuMode.value, [title]);

const toggleStar = async row => {
  const action = row.starred ? 'unstar' : 'star';
  emit('patch', { ids: [row.id], changes: { starred: !row.starred } });
  const done = await runAction({ ids: [row.id], action }, { notify: false });
  if (!done) {
    emit('patch', { ids: [row.id], changes: { starred: row.starred } });
    return;
  }
  emit('changed', { action, ids: [row.id] });
};

const range = computed(() =>
  paginationRange({
    page: props.meta.page,
    perPage: props.meta.perPage,
    total: props.meta.total,
  })
);

const hasPreviousPage = computed(() => props.meta.page > 1);
const hasNextPage = computed(
  () =>
    props.meta.page <
    lastPage({ perPage: props.meta.perPage, total: props.meta.total })
);

const emptyMessage = computed(() => {
  if (props.query) return t('WEBMAIL.EMPTY.SEARCH', { query: props.query });
  if (props.label) return t('WEBMAIL.EMPTY.LABEL');
  return t(`WEBMAIL.EMPTY.${(props.folder || 'inbox').toUpperCase()}`);
});

const showSkeleton = computed(() => props.isLoading && !rows.value.length);
</script>

<template>
  <section class="flex min-h-0 min-w-0 flex-1 flex-col">
    <div
      class="flex h-12 flex-shrink-0 items-center gap-1 border-b border-n-weak px-1 md:px-2"
      data-test="list-toolbar"
    >
      <label
        class="grid size-8 flex-shrink-0 cursor-pointer place-items-center"
        :title="t('WEBMAIL.LIST.SELECT_ALL')"
      >
        <span class="sr-only">{{ t('WEBMAIL.LIST.SELECT_ALL') }}</span>
        <Checkbox
          :model-value="allSelected"
          :indeterminate="someSelected"
          :disabled="!rows.length"
          data-test="select-all"
          @update:model-value="toggleAll"
        />
      </label>
      <Button
        type="button"
        icon="i-lucide-refresh-cw"
        variant="ghost"
        color="slate"
        size="sm"
        :aria-label="t('WEBMAIL.LIST.REFRESH')"
        :title="t('WEBMAIL.LIST.REFRESH')"
        :disabled="isLoading"
        data-test="list-refresh"
        @click="emit('refresh')"
      />
      <template v-if="selectedCount">
        <Button
          v-for="action in availableActions.primary"
          :key="action"
          type="button"
          :icon="ACTION_ICONS[action]"
          variant="ghost"
          color="slate"
          size="sm"
          :aria-label="t(actionLabelKey(action))"
          :title="t(actionLabelKey(action))"
          :disabled="isRunning"
          :data-test="`list-action-${action}`"
          @click="run(action)"
        />
        <div
          v-if="moreItems.length"
          v-on-click-outside="closeMenu"
          class="relative"
        >
          <Button
            type="button"
            icon="i-lucide-ellipsis-vertical"
            variant="ghost"
            color="slate"
            size="sm"
            :aria-label="t('WEBMAIL.LIST.MORE')"
            :title="t('WEBMAIL.LIST.MORE')"
            :aria-expanded="menuMode !== null"
            :disabled="isRunning"
            data-test="list-more"
            @click="menuMode = menuMode ? null : 'more'"
          />
          <DropdownMenu
            v-if="menuMode === 'more'"
            :menu-items="moreItems"
            class="top-full mt-1 min-w-52 ltr:left-0 rtl:right-0"
            data-test="list-more-menu"
            @action="onMoreAction"
          />
          <MailboxLabelMenu
            v-else-if="menuMode"
            :labels="labelMenuOptions"
            class="top-full mt-1 ltr:left-0 rtl:right-0"
            data-test="list-label-menu"
            @select="onLabelPicked"
          />
        </div>
        <span
          class="truncate px-1 text-sm text-n-slate-11"
          data-test="selected-count"
        >
          {{ t('WEBMAIL.LIST.SELECTED', selectedCount) }}
        </span>
      </template>
      <div class="flex items-center gap-1 ltr:ml-auto rtl:mr-auto">
        <span
          v-if="range.total"
          class="whitespace-nowrap px-1 text-sm tabular-nums text-n-slate-11"
          data-test="pagination"
        >
          {{ t('WEBMAIL.LIST.PAGINATION', range) }}
        </span>
        <Button
          type="button"
          icon="i-lucide-chevron-left"
          variant="ghost"
          color="slate"
          size="sm"
          class="rtl:rotate-180"
          :aria-label="t('WEBMAIL.LIST.PREVIOUS_PAGE')"
          :title="t('WEBMAIL.LIST.PREVIOUS_PAGE')"
          :disabled="!hasPreviousPage || isLoading"
          data-test="previous-page"
          @click="emit('page', meta.page - 1)"
        />
        <Button
          type="button"
          icon="i-lucide-chevron-right"
          variant="ghost"
          color="slate"
          size="sm"
          class="rtl:rotate-180"
          :aria-label="t('WEBMAIL.LIST.NEXT_PAGE')"
          :title="t('WEBMAIL.LIST.NEXT_PAGE')"
          :disabled="!hasNextPage || isLoading"
          data-test="next-page"
          @click="emit('page', meta.page + 1)"
        />
      </div>
    </div>

    <p
      v-if="query"
      class="flex-shrink-0 border-b border-n-weak px-4 py-2 text-sm text-n-slate-11"
    >
      {{ t('WEBMAIL.SEARCH.RESULTS', { query }) }}
    </p>

    <div class="min-h-0 flex-1 overflow-y-auto">
      <ul
        v-if="showSkeleton"
        class="flex flex-col"
        :aria-label="t('WEBMAIL.LIST.LOADING')"
        aria-busy="true"
        data-test="list-skeleton"
      >
        <li
          v-for="index in SKELETON_ROWS"
          :key="index"
          class="flex animate-pulse items-center gap-3 border-b border-n-weak px-4 py-3"
        >
          <span class="size-4 rounded bg-n-alpha-2" />
          <span class="size-7 rounded-full bg-n-alpha-2" />
          <span class="h-3 w-32 rounded bg-n-alpha-2" />
          <span class="h-3 flex-1 rounded bg-n-alpha-1" />
          <span class="h-3 w-10 rounded bg-n-alpha-2" />
        </li>
      </ul>
      <div
        v-else-if="hasError"
        class="flex flex-col items-center gap-3 px-6 py-16 text-center"
        role="alert"
        data-test="list-error"
      >
        <span class="i-lucide-circle-alert size-6 text-n-ruby-9" />
        <p class="text-sm text-n-slate-12">
          {{ t('WEBMAIL.LIST.LOAD_ERROR') }}
        </p>
        <Button
          type="button"
          :label="t('WEBMAIL.LIST.TRY_AGAIN')"
          variant="faded"
          color="slate"
          size="sm"
          @click="emit('refresh')"
        />
      </div>
      <div
        v-else-if="!rows.length"
        class="flex flex-col items-center gap-3 px-6 py-16 text-center"
        data-test="list-empty"
      >
        <span class="i-lucide-inbox size-8 text-n-slate-9" />
        <p class="max-w-sm text-sm text-n-slate-11">{{ emptyMessage }}</p>
      </div>
      <ul v-else class="flex flex-col" :aria-busy="isLoading">
        <MailboxThreadRow
          v-for="row in rows"
          :key="row.id"
          :row="row"
          :to="row.to"
          :selected="isSelected(row.id)"
          :label-colors="labelColors"
          @toggle-select="toggle"
          @toggle-star="toggleStar"
        />
      </ul>
    </div>
    <MailboxSyncFooter
      v-if="hasSyncStatus"
      :accounts="syncAccounts"
      :show-account="showInbox"
      :is-loading="isLoading"
      @refresh="emit('refresh')"
    />
  </section>
</template>
