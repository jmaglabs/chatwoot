<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import Button from 'dashboard/components-next/button/Button.vue';
import { folderLinkClass, listRoute } from '../helpers/folders';
import {
  remoteFolderCount,
  remoteFolderIcon,
  remoteFolderIndent,
  remoteFolderName,
} from '../helpers/remoteFolders';

const props = defineProps({
  accountId: { type: Number, required: true },
  // Email account of the folders; null asks the person to choose one.
  account: { type: Object, default: null },
  folders: { type: Array, default: () => [] },
  isLoading: { type: Boolean, default: false },
  error: { type: String, default: '' },
  activeId: { type: String, default: null },
});

const emit = defineEmits(['navigate', 'reload']);

const SKELETON_ROWS = 5;

const { t } = useI18n();

const title = computed(() =>
  props.account
    ? t('WEBMAIL.REMOTE.TITLE', {
        account: props.account.email || props.account.name,
      })
    : t('WEBMAIL.REMOTE.CHOOSE_TITLE')
);

const items = computed(() =>
  props.folders.map(folder => ({
    id: folder.id,
    name: remoteFolderName(folder, t),
    icon: remoteFolderIcon(folder),
    count: remoteFolderCount(folder),
    selectable: folder.selectable,
    style: { paddingInlineStart: remoteFolderIndent(folder) },
    isActive: folder.id === props.activeId,
    to: listRoute({
      accountId: props.accountId,
      remoteFolderId: folder.id,
      inboxId: props.account?.id,
    }),
  }))
);
</script>

<template>
  <section
    class="flex flex-col gap-1"
    :aria-label="title"
    data-test="remote-folders"
  >
    <h3
      class="break-words px-2 text-xs font-medium text-n-slate-10"
      data-test="remote-folders-title"
    >
      {{ title }}
    </h3>
    <p
      v-if="!account"
      class="px-2 text-sm text-n-slate-10"
      data-test="remote-folders-choose"
    >
      {{ t('WEBMAIL.REMOTE.CHOOSE_ACCOUNT') }}
    </p>
    <div
      v-else-if="error"
      class="flex flex-col items-start gap-2 px-2"
      role="alert"
      data-test="remote-folders-error"
    >
      <p class="text-sm text-n-ruby-11">{{ error }}</p>
      <Button
        type="button"
        :label="t('WEBMAIL.LIST.TRY_AGAIN')"
        variant="faded"
        color="slate"
        size="xs"
        @click="emit('reload')"
      />
    </div>
    <div
      v-else-if="isLoading && !items.length"
      class="flex animate-pulse flex-col gap-3 px-2 py-2"
      role="status"
      aria-busy="true"
      :aria-label="t('WEBMAIL.REMOTE.LOADING')"
      data-test="remote-folders-loading"
    >
      <span
        v-for="index in SKELETON_ROWS"
        :key="index"
        class="h-4 rounded bg-n-alpha-2"
      />
    </div>
    <ul v-else class="flex flex-col gap-0.5">
      <li v-for="item in items" :key="item.id">
        <router-link
          v-if="item.selectable"
          :to="item.to"
          class="!h-auto min-h-8 py-1"
          :class="folderLinkClass(item.isActive)"
          :style="item.style"
          :aria-current="item.isActive ? 'page' : undefined"
          :data-test="`remote-folder-${item.id}`"
          @click="emit('navigate')"
        >
          <span class="size-4 flex-shrink-0" :class="item.icon" />
          <span class="min-w-0 flex-1 break-words">{{ item.name }}</span>
          <span
            v-if="item.count"
            class="inline-grid h-5 min-w-5 flex-shrink-0 place-items-center rounded-full bg-n-slate-4 px-1 text-xxs font-medium leading-3 text-n-slate-12 dark:bg-n-slate-5"
            :data-test="`remote-folder-count-${item.id}`"
          >
            {{ item.count }}
          </span>
        </router-link>
        <span
          v-else
          class="flex min-h-8 min-w-0 items-center gap-2.5 px-2 py-1 text-sm text-n-slate-10"
          :style="item.style"
          :data-test="`remote-folder-${item.id}`"
        >
          <span class="size-4 flex-shrink-0" :class="item.icon" />
          <span class="min-w-0 flex-1 break-words">{{ item.name }}</span>
        </span>
      </li>
    </ul>
  </section>
</template>
