<script setup>
import { computed, ref, useId } from 'vue';
import { useI18n } from 'vue-i18n';
import { vOnClickOutside } from '@vueuse/components';

const props = defineProps({
  accountId: { type: Number, required: true },
  accounts: { type: Array, default: () => [] },
  selectedInboxId: { type: Number, default: null },
  totalUnread: { type: Number, default: 0 },
  canConnect: { type: Boolean, default: false },
});

const emit = defineEmits(['select']);

const { t } = useI18n();
const menuId = useId();
const isOpen = ref(false);

const selectedAccount = computed(
  () =>
    props.accounts.find(account => account.id === props.selectedInboxId) || null
);

const triggerTitle = computed(
  () => selectedAccount.value?.name || t('WEBMAIL.ACCOUNTS.ALL')
);

const triggerSubtitle = computed(() =>
  selectedAccount.value
    ? selectedAccount.value.email
    : t('WEBMAIL.ACCOUNTS.ALL_DESCRIPTION', props.accounts.length)
);

const triggerUnread = computed(() =>
  selectedAccount.value
    ? selectedAccount.value.unread_count || 0
    : props.totalUnread
);

const close = () => {
  isOpen.value = false;
};

const select = inboxId => {
  close();
  if (inboxId !== props.selectedInboxId) emit('select', inboxId);
};

const reconnectRoute = inboxId => ({
  name: 'settings_inbox_show',
  params: { accountId: props.accountId, inboxId },
});

const connectRoute = computed(() => ({
  name: 'settings_inboxes_page_channel',
  params: { accountId: props.accountId, sub_page: 'email' },
}));

const optionClass = isSelected => [
  'flex flex-1 min-w-0 items-center gap-3 rounded-lg px-2 py-1.5 text-start transition-colors hover:bg-n-alpha-1 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-brand',
  isSelected ? 'bg-n-alpha-2' : '',
];

const UNREAD_BADGE_CLASS =
  'inline-grid h-5 min-w-5 flex-shrink-0 place-items-center rounded-full bg-n-slate-4 px-1 text-xxs font-medium leading-3 text-n-slate-12 dark:bg-n-slate-5';

const RECONNECT_CHIP_CLASS =
  'inline-flex h-6 flex-shrink-0 items-center gap-1 rounded-md bg-n-amber-2 px-1.5 text-xs font-medium text-n-amber-11 outline outline-1 -outline-offset-1 outline-n-amber-4';
</script>

<template>
  <div
    v-on-click-outside="close"
    class="relative flex min-w-0 items-center gap-2"
    @keydown.esc="close"
  >
    <button
      type="button"
      class="flex min-w-0 max-w-full items-center gap-2 rounded-lg px-2 py-1 text-start transition-colors hover:bg-n-alpha-1 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-brand"
      :aria-label="`${t('WEBMAIL.ACCOUNTS.SWITCHER_LABEL')}: ${triggerTitle}`"
      :aria-expanded="isOpen"
      :aria-controls="menuId"
      data-test="account-switcher-trigger"
      @click="isOpen = !isOpen"
    >
      <span class="i-lucide-mail size-4 flex-shrink-0 text-n-slate-11" />
      <span class="flex min-w-0 flex-col">
        <span class="truncate text-sm font-medium text-n-slate-12">
          {{ triggerTitle }}
        </span>
        <span class="truncate text-xs text-n-slate-11">
          {{ triggerSubtitle }}
        </span>
      </span>
      <span
        v-if="triggerUnread"
        :class="UNREAD_BADGE_CLASS"
        :title="t('WEBMAIL.ACCOUNTS.UNREAD_BADGE', triggerUnread)"
      >
        {{ triggerUnread }}
      </span>
      <span
        class="i-lucide-chevron-down size-4 flex-shrink-0 text-n-slate-11"
      />
    </button>

    <template v-if="selectedAccount?.needs_reconnect">
      <router-link
        v-if="canConnect"
        :to="reconnectRoute(selectedAccount.id)"
        :class="RECONNECT_CHIP_CLASS"
        :title="t('WEBMAIL.ACCOUNTS.RECONNECT_HINT')"
        data-test="reconnect-selected"
      >
        <span class="i-lucide-refresh-cw size-3" />
        {{ t('WEBMAIL.ACCOUNTS.RECONNECT') }}
      </router-link>
      <span
        v-else
        :class="RECONNECT_CHIP_CLASS"
        :title="t('WEBMAIL.ACCOUNTS.RECONNECT_AGENT_HINT')"
        data-test="reconnect-selected"
      >
        {{ t('WEBMAIL.ACCOUNTS.RECONNECT') }}
      </span>
    </template>

    <div
      v-if="isOpen"
      :id="menuId"
      class="absolute top-full z-50 mt-1 flex w-[22rem] max-w-[calc(100vw-2rem)] flex-col rounded-xl bg-n-alpha-3 shadow-lg outline outline-1 outline-n-container backdrop-blur-[100px] ltr:left-0 rtl:right-0"
      data-test="account-switcher-menu"
    >
      <ul class="flex max-h-96 flex-col gap-0.5 overflow-y-auto p-1">
        <li class="flex items-center">
          <button
            type="button"
            :class="optionClass(!selectedInboxId)"
            :aria-current="!selectedInboxId ? 'true' : undefined"
            data-test="account-option-all"
            @click="select(null)"
          >
            <span class="i-lucide-inbox size-4 flex-shrink-0 text-n-slate-11" />
            <span class="flex min-w-0 flex-1 flex-col">
              <span class="truncate text-sm font-medium text-n-slate-12">
                {{ t('WEBMAIL.ACCOUNTS.ALL') }}
              </span>
              <span class="truncate text-xs text-n-slate-11">
                {{ t('WEBMAIL.ACCOUNTS.ALL_DESCRIPTION', accounts.length) }}
              </span>
            </span>
            <span
              v-if="totalUnread"
              :class="UNREAD_BADGE_CLASS"
              :title="t('WEBMAIL.ACCOUNTS.UNREAD_BADGE', totalUnread)"
            >
              {{ totalUnread }}
            </span>
          </button>
        </li>
        <li
          v-for="account in accounts"
          :key="account.id"
          class="flex items-center gap-1"
        >
          <button
            type="button"
            :class="optionClass(account.id === selectedInboxId)"
            :aria-current="account.id === selectedInboxId ? 'true' : undefined"
            :data-test="`account-option-${account.id}`"
            @click="select(account.id)"
          >
            <span class="i-lucide-mail size-4 flex-shrink-0 text-n-slate-11" />
            <span class="flex min-w-0 flex-1 flex-col">
              <span class="truncate text-sm font-medium text-n-slate-12">
                {{ account.name }}
              </span>
              <span class="truncate text-xs text-n-slate-11">
                {{ account.email }}
              </span>
            </span>
            <span
              v-if="account.unread_count"
              :class="UNREAD_BADGE_CLASS"
              :title="t('WEBMAIL.ACCOUNTS.UNREAD_BADGE', account.unread_count)"
            >
              {{ account.unread_count }}
            </span>
          </button>
          <template v-if="account.needs_reconnect">
            <router-link
              v-if="canConnect"
              :to="reconnectRoute(account.id)"
              :class="RECONNECT_CHIP_CLASS"
              :title="t('WEBMAIL.ACCOUNTS.RECONNECT_HINT')"
              :data-test="`reconnect-${account.id}`"
              @click="close"
            >
              {{ t('WEBMAIL.ACCOUNTS.RECONNECT') }}
            </router-link>
            <span
              v-else
              :class="RECONNECT_CHIP_CLASS"
              :title="t('WEBMAIL.ACCOUNTS.RECONNECT_AGENT_HINT')"
              :data-test="`reconnect-${account.id}`"
            >
              {{ t('WEBMAIL.ACCOUNTS.RECONNECT') }}
            </span>
          </template>
        </li>
      </ul>
      <div v-if="canConnect" class="border-t border-n-weak p-1">
        <router-link
          :to="connectRoute"
          class="flex items-center gap-2 rounded-lg px-2 py-2 text-sm font-medium text-n-slate-12 transition-colors hover:bg-n-alpha-1"
          data-test="connect-account"
          @click="close"
        >
          <span class="i-lucide-plus size-4 text-n-slate-11" />
          {{ t('WEBMAIL.ACCOUNTS.CONNECT') }}
        </router-link>
      </div>
    </div>
  </div>
</template>
