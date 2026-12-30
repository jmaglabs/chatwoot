<script setup>
// Search, command bar and new conversation. On the rail, only the icons.
import { useI18n } from 'vue-i18n';
import { useCommandBar } from '@chatwoot/jumpbar';
import { useKbd } from 'dashboard/composables/utils/useKbd';
import Button from 'dashboard/components-next/button/Button.vue';
import ComposeConversation from 'dashboard/components-next/NewConversation/ComposeConversation.vue';

defineProps({
  isIconOnly: { type: Boolean, default: false },
});

const { t } = useI18n();
const commandBar = useCommandBar();
const searchShortcut = useKbd([`$mod`, 'k']);
</script>

<template>
  <div class="flex gap-2 min-w-0" :class="{ 'justify-center': isIconOnly }">
    <RouterLink
      v-if="isIconOnly"
      :to="{ name: 'search' }"
      class="flex items-center justify-center size-8 rounded-lg outline outline-1 outline-n-weak bg-n-button-color transition-all duration-100 ease-out hover:bg-n-alpha-2 dark:hover:bg-n-slate-9/30"
      :title="t('COMBOBOX.SEARCH_PLACEHOLDER')"
      :aria-label="t('COMBOBOX.SEARCH_PLACEHOLDER')"
    >
      <span class="i-lucide-search size-4 text-n-slate-11" />
    </RouterLink>
    <div
      v-else
      class="flex items-center w-full min-w-0 h-7 max-md:h-11 rounded-lg outline outline-1 outline-n-weak bg-n-button-color transition-all duration-100 ease-out"
    >
      <RouterLink
        :to="{ name: 'search' }"
        class="flex flex-grow gap-2 items-center px-2 max-md:px-3 py-1 min-w-0 h-full"
        data-sidebar-search
      >
        <span
          class="flex-shrink-0 i-lucide-search size-4 max-md:size-[18px] text-n-slate-10"
        />
        <span
          class="flex-grow min-w-0 truncate text-start max-md:text-[15px] text-n-slate-10"
        >
          {{ t('SIDEBAR.SEARCH') }}
        </span>
      </RouterLink>
      <button
        type="button"
        class="flex-shrink-0 px-2 h-full text-xs tracking-wide whitespace-nowrap rounded-e-lg text-n-slate-10 hover:text-n-slate-12 hover:bg-n-alpha-2 dark:hover:bg-n-slate-9/30"
        :title="t('COMMAND_BAR.SEARCH_PLACEHOLDER')"
        @click="commandBar.open()"
      >
        {{ searchShortcut }}
      </button>
    </div>
    <ComposeConversation align="start">
      <template #trigger="{ isOpen }">
        <Button
          icon="i-lucide-pen-line"
          color="slate"
          size="sm"
          class="dark:hover:!bg-n-slate-9/30 !outline-n-weak !text-n-slate-11"
          :class="[
            isIconOnly ? '!size-8' : '!h-7 max-md:!size-11',
            { '!bg-n-alpha-2 dark:!bg-n-slate-9/30': isOpen },
          ]"
        />
      </template>
    </ComposeConversation>
  </div>
</template>
