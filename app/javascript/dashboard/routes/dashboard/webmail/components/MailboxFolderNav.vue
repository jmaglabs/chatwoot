<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { usePolicy } from 'dashboard/composables/usePolicy';
import MailboxRemoteFolders from './MailboxRemoteFolders.vue';
import {
  FOLDER_ICONS,
  MAILBOX_FOLDERS,
  folderLinkClass,
  listRoute,
} from '../helpers/folders';

const props = defineProps({
  accountId: { type: Number, required: true },
  inboxId: { type: Number, default: null },
  folder: { type: String, default: null },
  label: { type: String, default: null },
  counts: { type: Object, default: () => ({}) },
  labels: { type: Array, default: () => [] },
  // Folders of the email provider: { account, folders, isLoading, error,
  // activeId }. Without an account it asks to choose one; null hides them.
  remote: { type: Object, default: null },
});

const emit = defineEmits(['navigate', 'reloadRemote']);

const { t } = useI18n();
const { can } = usePolicy();

// Which count each folder shows next to its name.
const FOLDER_COUNTS = {
  inbox: 'inbox_unread',
  drafts: 'drafts',
  spam: 'spam',
};

const folders = computed(() =>
  MAILBOX_FOLDERS.filter(
    folder => folder !== 'drafts' || can('conversation_reply')
  ).map(folder => ({
    folder,
    title: t(`WEBMAIL.FOLDERS.${folder.toUpperCase()}`),
    icon: FOLDER_ICONS[folder],
    count: props.counts?.[FOLDER_COUNTS[folder]] || 0,
    isActive: !props.label && props.folder === folder,
    to: listRoute({
      accountId: props.accountId,
      folder,
      inboxId: props.inboxId,
    }),
  }))
);

const labelItems = computed(() =>
  props.labels.map(label => ({
    ...label,
    isActive: props.label === label.title,
    to: listRoute({
      accountId: props.accountId,
      label: label.title,
      inboxId: props.inboxId,
    }),
  }))
);
</script>

<template>
  <nav class="flex flex-col gap-4" :aria-label="t('WEBMAIL.FOLDERS.TITLE')">
    <ul class="flex flex-col gap-0.5">
      <li v-for="item in folders" :key="item.folder">
        <router-link
          :to="item.to"
          :class="folderLinkClass(item.isActive)"
          :aria-current="item.isActive ? 'page' : undefined"
          :data-test="`folder-${item.folder}`"
          @click="emit('navigate')"
        >
          <span class="size-4 flex-shrink-0" :class="item.icon" />
          <span class="min-w-0 flex-1 truncate">{{ item.title }}</span>
          <span
            v-if="item.count"
            class="inline-grid h-5 min-w-5 flex-shrink-0 place-items-center rounded-full bg-n-slate-4 px-1 text-xxs font-medium leading-3 text-n-slate-12 dark:bg-n-slate-5"
            :data-test="`folder-count-${item.folder}`"
          >
            {{ item.count }}
          </span>
        </router-link>
      </li>
    </ul>

    <MailboxRemoteFolders
      v-if="remote"
      v-bind="remote"
      :account-id="accountId"
      @navigate="emit('navigate')"
      @reload="emit('reloadRemote')"
    />

    <section class="flex flex-col gap-1">
      <h3
        class="px-2 text-xs font-medium uppercase tracking-wide text-n-slate-10"
      >
        {{ t('WEBMAIL.LABELS.TITLE') }}
      </h3>
      <p v-if="!labelItems.length" class="px-2 text-sm text-n-slate-10">
        {{ t('WEBMAIL.LABELS.EMPTY') }}
      </p>
      <ul v-else class="flex flex-col gap-0.5">
        <li v-for="item in labelItems" :key="item.id">
          <router-link
            :to="item.to"
            :class="folderLinkClass(item.isActive)"
            :aria-current="item.isActive ? 'page' : undefined"
            :title="item.description || item.title"
            :data-test="`label-${item.title}`"
            @click="emit('navigate')"
          >
            <span
              class="mx-1 size-2 flex-shrink-0 rounded-sm"
              :style="{ background: item.color }"
            />
            <span class="min-w-0 flex-1 truncate">{{ item.title }}</span>
          </router-link>
        </li>
      </ul>
    </section>
  </nav>
</template>
