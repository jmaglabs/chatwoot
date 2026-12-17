<script setup>
import Icon from 'dashboard/components-next/icon/Icon.vue';

// Way from the "E-mails" tab of the Caixa de Entrada to the full mailbox
// (Webmail keeps its own page and route). The text wraps on narrow screens.
defineProps({
  to: { type: [String, Object], required: true },
  unreadCount: { type: Number, default: 0 },
});
</script>

<template>
  <router-link
    :to="to"
    class="flex items-center min-w-0 gap-3 px-3 py-2 mx-2 mb-2 rounded-lg outline outline-1 outline-n-container bg-n-alpha-1 hover:bg-n-alpha-2 focus-visible:outline-2 focus-visible:outline-n-brand"
    data-test="inbox-webmail-link"
  >
    <span
      class="grid flex-shrink-0 rounded-full size-8 place-items-center bg-n-alpha-2"
      aria-hidden="true"
    >
      <Icon icon="i-lucide-mail" class="size-4 text-n-slate-11" />
    </span>
    <span class="flex flex-col flex-1 min-w-0 gap-0.5">
      <span class="flex flex-wrap items-center gap-x-2 gap-y-0.5">
        <span class="text-sm font-medium text-n-slate-12">
          {{ $t('INBOX.WEBMAIL.TITLE') }}
        </span>
        <span
          v-if="unreadCount > 0"
          class="px-1.5 py-px text-xs font-medium rounded-md bg-n-blue-3 text-n-blue-11"
          data-test="inbox-webmail-unread"
        >
          {{ $t('INBOX.WEBMAIL.UNREAD', { count: unreadCount }) }}
        </span>
      </span>
      <span class="text-xs break-words text-n-slate-11">
        {{ $t('INBOX.WEBMAIL.DESCRIPTION') }}
      </span>
    </span>
    <Icon
      icon="i-lucide-arrow-up-right"
      class="flex-shrink-0 size-4 text-n-blue-11"
    />
    <span class="sr-only">{{ $t('INBOX.WEBMAIL.OPEN') }}</span>
  </router-link>
</template>
