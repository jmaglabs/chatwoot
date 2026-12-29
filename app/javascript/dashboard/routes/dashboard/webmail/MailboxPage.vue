<script setup>
import { computed, onBeforeUnmount, ref, useId, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute, useRouter } from 'vue-router';
import { debounce } from '@chatwoot/utils';
import { useMapGetter, useStore } from 'dashboard/composables/store';
import { usePolicy } from 'dashboard/composables/usePolicy';
import { useEmitter } from 'dashboard/composables/emitter';
import { BUS_EVENTS } from 'shared/constants/busEvents';
import WebmailAPI from 'dashboard/api/webmail';
import Button from 'dashboard/components-next/button/Button.vue';
import MailboxAccountSwitcher from './components/MailboxAccountSwitcher.vue';
import MailboxFolderNav from './components/MailboxFolderNav.vue';
import MailboxThreadList from './components/MailboxThreadList.vue';
import MailboxDraftList from './components/MailboxDraftList.vue';
import MailboxThreadView from './components/MailboxThreadView.vue';
import MailboxComposer from './components/MailboxComposer.vue';
import MailboxRemoteList from './components/MailboxRemoteList.vue';
import MailboxRemoteMessage from './components/MailboxRemoteMessage.vue';
import { useMailboxList } from './composables/useMailboxList';
import { useRemoteFolders } from './composables/useRemoteFolders';
import {
  WEBMAIL_ROUTES,
  apiFolderFor,
  composeRoute,
  getMailboxContext,
  listRoute,
} from './helpers/folders';
import {
  getStoredInboxId,
  resolveInboxSelection,
  storeInboxId,
} from './helpers/selectedAccount';

// Realtime events come in bursts (message + conversation update), so the
// mailbox refreshes once after they settle.
const REALTIME_DEBOUNCE_MS = 1000;
// The last IMAP sync under the list comes with the accounts; IMAP runs every
// minute, so the accounts reload at the same pace while the page is visible.
const ACCOUNTS_POLL_MS = 60 * 1000;

const { t } = useI18n();
const { can } = usePolicy();
const route = useRoute();
const router = useRouter();
const store = useStore();

const accounts = useMapGetter('webmail/getAccounts');
const totalUnread = useMapGetter('webmail/getTotalUnread');
const canConnect = useMapGetter('webmail/getCanConnect');
const accountFlags = useMapGetter('webmail/getUIFlags');
const currentUser = useMapGetter('getCurrentUser');

const accountId = computed(() => Number(route.params.accountId));
const context = computed(() => getMailboxContext(route));
const canReply = computed(() => can('conversation_reply'));
const isCompose = computed(() => route.name === WEBMAIL_ROUTES.COMPOSE);
const isDraftsFolder = computed(
  () => !context.value.label && context.value.folder === 'drafts'
);

// An old link to the compose form or the drafts, for who only reads.
watch(
  () => !canReply.value && (isCompose.value || isDraftsFolder.value),
  isBlocked => {
    if (isBlocked) router.replace(listRoute({ accountId: accountId.value }));
  },
  { immediate: true }
);

const hasFetchedAccounts = computed(() =>
  Boolean(accountFlags.value?.hasFetched)
);
const hasAccounts = computed(() => accounts.value.length > 0);

const fetchAccounts = () => store.dispatch('webmail/fetchAccounts');

// The sidebar usually loaded the accounts already (it shows the badge).
if (!accountFlags.value?.hasFetched && !accountFlags.value?.isFetching) {
  fetchAccounts();
}

// --- Selected email account (?inbox_id), remembered per user ---------------

const isSelectionResolved = ref(false);

const replaceInboxQuery = inboxId => {
  const query = { ...route.query };
  if (inboxId) query.inbox_id = String(inboxId);
  else delete query.inbox_id;
  router.replace({ name: route.name, params: route.params, query });
};

const resolveSelection = () => {
  if (!hasFetchedAccounts.value) return;
  const { inboxId, redirect } = resolveInboxSelection({
    queryInboxId: context.value.inboxId,
    storedInboxId: getStoredInboxId({
      userId: currentUser.value?.id,
      accountId: accountId.value,
    }),
    accessibleInboxIds: accounts.value.map(account => account.id),
  });
  if (redirect) {
    isSelectionResolved.value = false;
    replaceInboxQuery(inboxId);
    return;
  }
  isSelectionResolved.value = true;
};

watch(
  [hasFetchedAccounts, () => context.value.inboxId, accounts],
  resolveSelection,
  { immediate: true }
);

const selectedInboxId = computed(() =>
  isSelectionResolved.value ? context.value.inboxId : null
);
const isReady = computed(() => isSelectionResolved.value && hasAccounts.value);
// "Todas as contas" with more than one account: rows show their account.
const showInbox = computed(
  () => !selectedInboxId.value && accounts.value.length > 1
);

const syncAccounts = computed(() =>
  selectedInboxId.value
    ? accounts.value.filter(account => account.id === selectedInboxId.value)
    : accounts.value
);

const onSelectInbox = inboxId => {
  storeInboxId({
    userId: currentUser.value?.id,
    accountId: accountId.value,
    inboxId,
  });
  if (isCompose.value) {
    // Keeps what is being written; the account only changes the way back.
    router.replace(
      composeRoute({
        accountId: accountId.value,
        inboxId,
        draftId: context.value.draftId,
      })
    );
    return;
  }
  router.push(
    listRoute({
      accountId: accountId.value,
      folder: context.value.folder,
      label: context.value.label,
      inboxId,
      query: context.value.query,
    })
  );
};

// --- Folder counts and account labels ----------------------------------------

const folderCounts = ref({});
const labels = ref([]);
let foldersRequest = 0;

const fetchFolders = async () => {
  if (!isReady.value) return;
  foldersRequest += 1;
  const request = foldersRequest;
  try {
    const { data } = await WebmailAPI.getFolders({
      inboxId: selectedInboxId.value,
    });
    if (request !== foldersRequest) return;
    folderCounts.value = data?.counts || {};
    labels.value = data?.labels || [];
  } catch (error) {
    // The last counts stay; the list shows its own errors.
  }
};

watch([isReady, selectedInboxId], fetchFolders, { immediate: true });

// --- Folders of the email provider -------------------------------------------

const isRemote = computed(() => Boolean(context.value.remoteFolderId));

// Each account has its own folders, so "Todas as contas" only shows them when
// there is a single account.
const remoteAccount = computed(() => {
  if (!isReady.value || syncAccounts.value.length !== 1) return null;
  const [account] = syncAccounts.value;
  return account.remote_folders ? account : null;
});

const {
  folders: remoteFolders,
  isLoading: isLoadingRemoteFolders,
  errorMessage: remoteFoldersError,
  fetchRemoteFolders,
} = useRemoteFolders(computed(() => remoteAccount.value?.id ?? null));

const remoteNav = computed(() => {
  if (!syncAccounts.value.some(account => account.remote_folders)) return null;
  return {
    account: remoteAccount.value,
    folders: remoteFolders.value,
    isLoading: isLoadingRemoteFolders.value,
    error: remoteFoldersError.value,
    activeId: context.value.remoteFolderId,
  };
});

const openRemoteFolder = computed(
  () =>
    remoteFolders.value.find(
      folder => folder.id === context.value.remoteFolderId
    ) || null
);

// An address of a folder without its account, or of who cannot read it.
watch(
  () => isRemote.value && isReady.value && !remoteAccount.value,
  isBlocked => {
    if (!isBlocked) return;
    router.replace(
      listRoute({
        accountId: accountId.value,
        inboxId: selectedInboxId.value,
      })
    );
  },
  { immediate: true }
);

// --- Thread list --------------------------------------------------------------

const {
  threads,
  meta,
  isLoading,
  hasError,
  hasLoaded,
  fetchThreads,
  updateThreads,
} = useMailboxList();

const listParams = computed(() => ({
  folder: apiFolderFor(context.value),
  inboxId: selectedInboxId.value,
  label: context.value.label,
  query: context.value.query,
  page: context.value.page,
}));

// The list also backs the previous/next arrows of the read view.
const needsThreadList = computed(
  () =>
    isReady.value &&
    !isCompose.value &&
    !isDraftsFolder.value &&
    !isRemote.value
);

let loadedListKey = null;

watch(
  () => (needsThreadList.value ? JSON.stringify(listParams.value) : null),
  key => {
    if (!key) return;
    // Coming back to the same list (from a thread or the compose form)
    // keeps the rows on screen while they refresh.
    const silent = key === loadedListKey && hasLoaded.value;
    loadedListKey = key;
    fetchThreads(listParams.value, { silent });
  },
  { immediate: true }
);

// Threads for the previous/next arrows; only when they come from the same
// folder or label the open thread belongs to.
const neighborThreads = computed(() =>
  needsThreadList.value ? threads.value : []
);

const refreshList = ({ silent = true } = {}) => {
  if (needsThreadList.value) fetchThreads(listParams.value, { silent });
};

const refreshAll = () => {
  refreshList();
  fetchFolders();
  fetchAccounts();
};

const onRefresh = () => {
  refreshList({ silent: false });
  fetchFolders();
  fetchAccounts();
};

const onPatch = ({ ids = [], changes = {} } = {}) =>
  updateThreads(ids, changes);

const onRead = threadId => {
  updateThreads([threadId], { unread: false });
  fetchFolders();
  fetchAccounts();
};

const goToPage = page => {
  router.push(
    listRoute({
      accountId: accountId.value,
      folder: context.value.folder,
      label: context.value.label,
      remoteFolderId: context.value.remoteFolderId,
      inboxId: selectedInboxId.value,
      page,
      query: context.value.query,
    })
  );
};

// --- Search -------------------------------------------------------------------

const searchId = useId();
const searchText = ref(context.value.query);

watch(
  () => context.value.query,
  query => {
    searchText.value = query;
  }
);

const searchIn = query => {
  // Drafts have no search; searching from there looks in the inbox.
  const folder = isDraftsFolder.value ? null : context.value.folder;
  router.push(
    listRoute({
      accountId: accountId.value,
      folder,
      label: context.value.label,
      remoteFolderId: context.value.remoteFolderId,
      inboxId: selectedInboxId.value,
      query,
    })
  );
};

const submitSearch = () => searchIn(searchText.value.trim());

const clearSearch = () => {
  searchText.value = '';
  if (context.value.query) searchIn('');
};

// --- Compose and mobile folder menu -----------------------------------------

const isFolderMenuOpen = ref(false);

const openCompose = () => {
  isFolderMenuOpen.value = false;
  router.push(
    composeRoute({ accountId: accountId.value, inboxId: selectedInboxId.value })
  );
};

const closeFolderMenu = () => {
  isFolderMenuOpen.value = false;
};

const connectRoute = computed(() => ({
  name: 'settings_inboxes_page_channel',
  params: { accountId: accountId.value, sub_page: 'email' },
}));

// --- Realtime -------------------------------------------------------------------

// Bumped when the open thread changed, so the read view reloads it.
const threadRefreshToken = ref(0);
const changedThreadIds = new Set();
let isUnmounted = false;

const applyRealtimeChanges = debounce(() => {
  const ids = new Set(changedThreadIds);
  changedThreadIds.clear();
  if (isUnmounted || !isReady.value) return;
  fetchFolders();
  refreshList();
  if (context.value.threadId && ids.has(context.value.threadId)) {
    threadRefreshToken.value += 1;
  }
}, REALTIME_DEBOUNCE_MS);

// Message events carry conversation_id; conversation events carry the id.
useEmitter(BUS_EVENTS.WEBMAIL_UPDATED, (data = {}) => {
  const threadId = Number(data?.conversation_id ?? data?.id);
  if (threadId) changedThreadIds.add(threadId);
  applyRealtimeChanges();
});

const accountsPoll = setInterval(() => {
  if (document.visibilityState === 'visible') fetchAccounts();
}, ACCOUNTS_POLL_MS);

onBeforeUnmount(() => {
  clearInterval(accountsPoll);
  isUnmounted = true;
});
</script>

<template>
  <section
    class="flex h-full min-h-0 w-full min-w-0 flex-1 flex-col bg-n-surface-1"
    data-test="mailbox-page"
  >
    <h1 class="sr-only">{{ t('WEBMAIL.TITLE') }}</h1>
    <header
      class="flex h-14 flex-shrink-0 items-center gap-2 border-b border-n-weak px-2 md:px-4"
    >
      <Button
        v-if="hasAccounts"
        type="button"
        icon="i-lucide-panel-left"
        variant="ghost"
        color="slate"
        size="sm"
        class="md:hidden"
        :aria-label="t('WEBMAIL.FOLDERS.MENU')"
        :title="t('WEBMAIL.FOLDERS.MENU')"
        :aria-expanded="isFolderMenuOpen"
        data-test="open-folders"
        @click="isFolderMenuOpen = true"
      />
      <MailboxAccountSwitcher
        v-if="hasAccounts"
        :account-id="accountId"
        :accounts="accounts"
        :selected-inbox-id="selectedInboxId"
        :total-unread="totalUnread"
        :can-connect="canConnect"
        class="min-w-0 flex-shrink"
        @select="onSelectInbox"
      />
      <span v-else class="text-base font-medium text-n-slate-12">
        {{ t('WEBMAIL.TITLE') }}
      </span>
      <form
        v-if="hasAccounts"
        role="search"
        class="min-w-16 flex-1 md:max-w-md ltr:ml-auto rtl:mr-auto"
        data-test="mailbox-search"
        @submit.prevent="submitSearch"
      >
        <label :for="searchId" class="sr-only">
          {{ t('WEBMAIL.SEARCH.LABEL') }}
        </label>
        <div class="relative">
          <span
            class="i-lucide-search pointer-events-none absolute top-1/2 size-4 -translate-y-1/2 text-n-slate-10 ltr:left-2.5 rtl:right-2.5"
            aria-hidden="true"
          />
          <input
            :id="searchId"
            v-model="searchText"
            type="text"
            enterkeyhint="search"
            autocomplete="off"
            :placeholder="t('WEBMAIL.SEARCH.PLACEHOLDER')"
            class="reset-base !mb-0 h-8 w-full rounded-lg border-0 bg-n-alpha-2 px-8 text-sm text-n-slate-12 outline outline-1 -outline-offset-1 outline-transparent placeholder:text-n-slate-10 focus:outline-n-brand"
            data-test="mailbox-search-input"
            @keydown.esc="clearSearch"
          />
          <button
            v-if="searchText"
            type="button"
            class="absolute top-1/2 grid size-6 -translate-y-1/2 place-items-center rounded-md text-n-slate-11 hover:bg-n-alpha-2 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-brand ltr:right-1 rtl:left-1"
            :aria-label="t('WEBMAIL.SEARCH.CLEAR')"
            :title="t('WEBMAIL.SEARCH.CLEAR')"
            data-test="mailbox-search-clear"
            @click="clearSearch"
          >
            <span class="i-lucide-x size-3.5" aria-hidden="true" />
          </button>
        </div>
      </form>
      <Button
        v-if="hasAccounts && canReply"
        type="button"
        icon="i-lucide-square-pen"
        size="sm"
        class="flex-shrink-0 md:hidden"
        :aria-label="t('WEBMAIL.COMPOSE_BUTTON')"
        :title="t('WEBMAIL.COMPOSE_BUTTON')"
        data-test="compose-mobile"
        @click="openCompose"
      />
    </header>

    <div
      v-if="!hasFetchedAccounts"
      class="flex flex-1 animate-pulse gap-4 p-4"
      role="status"
      aria-busy="true"
      :aria-label="t('WEBMAIL.LIST.LOADING')"
      data-test="mailbox-loading"
    >
      <span class="hidden h-64 w-52 rounded-xl bg-n-alpha-1 md:block" />
      <span class="h-64 flex-1 rounded-xl bg-n-alpha-1" />
    </div>

    <div
      v-else-if="!hasAccounts && accountFlags.hasError"
      class="flex flex-1 flex-col items-center justify-center gap-3 p-8 text-center"
      role="alert"
      data-test="mailbox-accounts-error"
    >
      <span class="i-lucide-circle-alert size-6 text-n-ruby-9" />
      <p class="max-w-md text-sm text-n-slate-12">
        {{ t('WEBMAIL.ACCOUNTS.LOAD_ERROR') }}
      </p>
      <Button
        type="button"
        :label="t('WEBMAIL.LIST.TRY_AGAIN')"
        variant="faded"
        color="slate"
        size="sm"
        :is-loading="accountFlags.isFetching"
        @click="fetchAccounts"
      />
    </div>

    <div
      v-else-if="!hasAccounts"
      class="flex flex-1 flex-col items-center justify-center gap-3 p-8 text-center"
      data-test="mailbox-no-accounts"
    >
      <span class="i-lucide-mail size-8 text-n-slate-10" aria-hidden="true" />
      <h2 class="text-base font-medium text-n-slate-12">
        {{ t('WEBMAIL.EMPTY.NO_ACCOUNTS') }}
      </h2>
      <p class="max-w-md text-sm text-n-slate-11">
        {{
          canConnect
            ? t('WEBMAIL.EMPTY.NO_ACCOUNTS_ADMIN')
            : t('WEBMAIL.EMPTY.NO_ACCOUNTS_AGENT')
        }}
      </p>
      <router-link
        v-if="canConnect"
        :to="connectRoute"
        class="inline-flex h-8 items-center gap-2 rounded-lg bg-n-brand px-3 text-sm font-medium text-white hover:brightness-110 focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-n-brand"
        data-test="mailbox-connect"
      >
        <span class="i-lucide-plus size-4" aria-hidden="true" />
        {{ t('WEBMAIL.ACCOUNTS.CONNECT') }}
      </router-link>
    </div>

    <div v-else class="flex min-h-0 flex-1">
      <aside
        class="hidden w-56 flex-shrink-0 flex-col gap-3 overflow-y-auto border-n-weak p-3 md:flex ltr:border-r rtl:border-l"
        :aria-label="t('WEBMAIL.FOLDERS.TITLE')"
      >
        <Button
          v-if="canReply"
          type="button"
          :label="t('WEBMAIL.COMPOSE_BUTTON')"
          icon="i-lucide-square-pen"
          size="sm"
          class="w-full"
          data-test="compose-button"
          @click="openCompose"
        />
        <MailboxFolderNav
          :account-id="accountId"
          :inbox-id="selectedInboxId"
          :folder="isCompose ? null : context.folder"
          :label="context.label"
          :counts="folderCounts"
          :labels="labels"
          :remote="remoteNav"
          @reload-remote="fetchRemoteFolders"
        />
      </aside>

      <div v-if="isSelectionResolved" class="flex min-h-0 min-w-0 flex-1">
        <MailboxComposer
          v-if="isCompose"
          :account-id="accountId"
          :inbox-id="selectedInboxId"
          :accounts="accounts"
          :draft-id="context.draftId"
          @changed="refreshAll"
        />
        <MailboxThreadView
          v-else-if="context.threadId"
          :account-id="accountId"
          :thread-id="context.threadId"
          :folder="context.folder"
          :label="context.label"
          :inbox-id="selectedInboxId"
          :page="context.page"
          :query="context.query"
          :draft-id="context.draftId"
          :reply-mode="context.replyMode"
          :reply-message-id="context.replyMessageId"
          :threads="neighborThreads"
          :labels="labels"
          :refresh-token="threadRefreshToken"
          @read="onRead"
          @changed="refreshAll"
          @patch="onPatch"
        />
        <template v-else-if="isRemote">
          <template v-if="remoteAccount">
            <MailboxRemoteList
              v-show="!context.remoteMessageId"
              :account-id="accountId"
              :inbox-id="remoteAccount.id"
              :folder-id="context.remoteFolderId"
              :folder="openRemoteFolder"
              :page="context.page"
              :query="context.query"
              :active="!context.remoteMessageId"
              @page="goToPage"
              @reload-folders="fetchRemoteFolders"
            />
            <MailboxRemoteMessage
              v-if="context.remoteMessageId"
              :account-id="accountId"
              :account="remoteAccount"
              :folder-id="context.remoteFolderId"
              :message-id="context.remoteMessageId"
              :page="context.page"
              :query="context.query"
              @changed="refreshAll"
            />
          </template>
        </template>
        <MailboxDraftList
          v-else-if="isDraftsFolder"
          :account-id="accountId"
          :inbox-id="selectedInboxId"
          :page="context.page"
          :show-inbox="showInbox"
          @changed="refreshAll"
          @page="goToPage"
        />
        <MailboxThreadList
          v-else
          :account-id="accountId"
          :folder="context.folder"
          :label="context.label"
          :inbox-id="selectedInboxId"
          :query="context.query"
          :threads="threads"
          :meta="meta"
          :is-loading="isLoading"
          :has-error="hasError"
          :show-inbox="showInbox"
          :labels="labels"
          :sync-accounts="syncAccounts"
          @refresh="onRefresh"
          @changed="refreshAll"
          @patch="onPatch"
          @page="goToPage"
        />
      </div>
    </div>

    <div
      v-if="isFolderMenuOpen && hasAccounts"
      class="fixed inset-0 z-50 flex md:hidden"
      data-test="mobile-folders"
      @keydown.esc="closeFolderMenu"
    >
      <button
        type="button"
        class="absolute inset-0 bg-n-alpha-black1"
        :aria-label="t('WEBMAIL.FOLDERS.CLOSE_MENU')"
        tabindex="-1"
        @click="closeFolderMenu"
      />
      <nav
        class="relative flex h-full w-72 max-w-[85vw] flex-col gap-3 overflow-y-auto bg-n-solid-2 p-3 shadow-lg"
        :aria-label="t('WEBMAIL.FOLDERS.TITLE')"
      >
        <div class="flex items-center justify-between">
          <span class="text-sm font-medium text-n-slate-12">
            {{ t('WEBMAIL.FOLDERS.TITLE') }}
          </span>
          <Button
            type="button"
            icon="i-lucide-x"
            variant="ghost"
            color="slate"
            size="sm"
            :aria-label="t('WEBMAIL.FOLDERS.CLOSE_MENU')"
            :title="t('WEBMAIL.FOLDERS.CLOSE_MENU')"
            data-test="close-folders"
            @click="closeFolderMenu"
          />
        </div>
        <Button
          v-if="canReply"
          type="button"
          :label="t('WEBMAIL.COMPOSE_BUTTON')"
          icon="i-lucide-square-pen"
          size="sm"
          class="w-full"
          @click="openCompose"
        />
        <MailboxFolderNav
          :account-id="accountId"
          :inbox-id="selectedInboxId"
          :folder="isCompose ? null : context.folder"
          :label="context.label"
          :counts="folderCounts"
          :labels="labels"
          :remote="remoteNav"
          @reload-remote="fetchRemoteFolders"
          @navigate="closeFolderMenu"
        />
      </nav>
    </div>
  </section>
</template>
