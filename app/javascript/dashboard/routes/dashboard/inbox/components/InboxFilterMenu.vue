<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import {
  DEFAULT_INBOX_TAB,
  INBOX_REASONS,
  INBOX_TABS,
} from '../helpers/inboxFilters';

import Icon from 'dashboard/components-next/icon/Icon.vue';
import Checkbox from 'dashboard/components-next/checkbox/Checkbox.vue';
import ChannelIcon from 'dashboard/components-next/icon/ChannelIcon.vue';

const props = defineProps({
  inboxes: { type: Array, default: () => [] },
  inboxId: { type: Number, default: null },
  // Which notifications the list shows (Tudo, Não lidas, Conversas...). Some
  // cards of the Resumo open the Conversas page instead, so the views live here.
  tab: { type: String, default: DEFAULT_INBOX_TAB },
  reasons: { type: Array, default: () => [] },
  // The Menções tab already means one reason: no other reason applies there.
  showReasons: { type: Boolean, default: true },
});

const emit = defineEmits([
  'update:inboxId',
  'update:reasons',
  'update:tab',
  'clear',
]);

const { t } = useI18n();

const reasonOptions = computed(() =>
  INBOX_REASONS.map(key => ({
    key,
    // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
    label: t(`INBOX.FILTERS.REASONS.${key.toUpperCase()}`),
  }))
);

const tabOptions = computed(() =>
  INBOX_TABS.map(({ key, icon }) => ({
    key,
    icon,
    // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
    label: t(`INBOX.TABS.${key.toUpperCase()}`),
  }))
);

const hasFilters = computed(
  () =>
    !!props.inboxId ||
    props.tab !== DEFAULT_INBOX_TAB ||
    props.reasons.length > 0
);

const toggleReason = key => {
  const reasons = props.reasons.includes(key)
    ? props.reasons.filter(reason => reason !== key)
    : [...props.reasons, key];
  emit('update:reasons', reasons);
};

const selectInbox = id => {
  emit('update:inboxId', props.inboxId === id ? null : id);
};
</script>

<template>
  <div
    class="flex flex-col w-72 max-w-[calc(100vw-2rem)] max-h-[70vh] overflow-y-auto bg-n-alpha-3 backdrop-blur-[100px] outline outline-1 outline-n-container shadow-lg z-50 rounded-xl divide-y divide-n-weak dark:divide-n-strong"
  >
    <div class="flex items-center justify-between gap-2 px-3 py-2.5">
      <span class="text-sm font-medium text-n-slate-12">
        {{ $t('INBOX.FILTERS.TITLE') }}
      </span>
      <button
        v-if="hasFilters"
        type="button"
        class="text-xs font-medium text-n-blue-11 hover:underline"
        @click="emit('clear')"
      >
        {{ $t('INBOX.FILTERS.CLEAR') }}
      </button>
    </div>
    <section class="flex flex-col py-1.5">
      <span class="px-3 py-1 text-xs font-medium text-n-slate-11">
        {{ $t('INBOX.FILTERS.SHOW') }}
      </span>
      <button
        v-for="option in tabOptions"
        :key="option.key"
        type="button"
        class="flex items-center gap-2 px-3 py-1.5 text-sm text-start hover:bg-n-alpha-2"
        :class="
          tab === option.key ? 'text-n-slate-12 font-medium' : 'text-n-slate-11'
        "
        :aria-pressed="tab === option.key"
        :data-tab="option.key"
        @click="emit('update:tab', option.key)"
      >
        <Icon :icon="option.icon" class="flex-shrink-0 size-4" />
        <span class="flex-1 min-w-0 break-words">{{ option.label }}</span>
        <Icon
          v-if="tab === option.key"
          icon="i-lucide-check"
          class="flex-shrink-0 size-4 text-n-blue-11"
        />
      </button>
    </section>
    <section class="flex flex-col py-1.5">
      <span class="px-3 py-1 text-xs font-medium text-n-slate-11">
        {{ $t('INBOX.FILTERS.INBOX') }}
      </span>
      <button
        type="button"
        class="flex items-center gap-2 px-3 py-1.5 text-sm text-start hover:bg-n-alpha-2"
        :class="!inboxId ? 'text-n-slate-12 font-medium' : 'text-n-slate-11'"
        data-inbox="all"
        @click="emit('update:inboxId', null)"
      >
        <Icon icon="i-lucide-inbox" class="flex-shrink-0 size-4" />
        <span class="flex-1 min-w-0 break-words">
          {{ $t('INBOX.FILTERS.ALL_INBOXES') }}
        </span>
        <Icon
          v-if="!inboxId"
          icon="i-lucide-check"
          class="flex-shrink-0 size-4 text-n-blue-11"
        />
      </button>
      <button
        v-for="inbox in inboxes"
        :key="inbox.id"
        type="button"
        class="flex items-center gap-2 px-3 py-1.5 text-sm text-start hover:bg-n-alpha-2"
        :class="
          inboxId === inbox.id
            ? 'text-n-slate-12 font-medium'
            : 'text-n-slate-11'
        "
        :data-inbox="inbox.id"
        @click="selectInbox(inbox.id)"
      >
        <ChannelIcon :inbox="inbox" class="flex-shrink-0 size-4" />
        <span class="flex-1 min-w-0 break-words">{{ inbox.name }}</span>
        <Icon
          v-if="inboxId === inbox.id"
          icon="i-lucide-check"
          class="flex-shrink-0 size-4 text-n-blue-11"
        />
      </button>
    </section>
    <section v-if="showReasons" class="flex flex-col py-1.5">
      <span class="px-3 py-1 text-xs font-medium text-n-slate-11">
        {{ $t('INBOX.FILTERS.REASON') }}
      </span>
      <label
        v-for="option in reasonOptions"
        :key="option.key"
        class="flex items-center gap-2 px-3 py-1.5 text-sm cursor-pointer text-n-slate-12 hover:bg-n-alpha-2"
        :data-reason="option.key"
      >
        <Checkbox
          :model-value="reasons.includes(option.key)"
          @change="toggleReason(option.key)"
        />
        <span class="flex-1 min-w-0 break-words">{{ option.label }}</span>
      </label>
    </section>
  </div>
</template>
