<script setup>
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { vOnClickOutside } from '@vueuse/components';

import Button from 'dashboard/components-next/button/Button.vue';
import DropdownMenu from 'dashboard/components-next/dropdown-menu/DropdownMenu.vue';

// One menu in "Menus de atendimento": name, how many keys and which inboxes use it. Clicking opens the editor.
const props = defineProps({
  menu: { type: Object, required: true },
  inboxNames: { type: String, default: '' },
});

const emit = defineEmits(['open', 'action']);
const { t } = useI18n();
const isMenuOpen = ref(false);

const optionsCount = computed(() => props.menu.options?.length || 0);

const menuItems = computed(() => [
  {
    label: t('CALL_MENUS.PAGE.EDIT'),
    icon: 'i-lucide-pencil',
    action: 'edit',
    value: 'edit',
  },
  {
    label: t('CALL_MENUS.PAGE.DUPLICATE'),
    icon: 'i-lucide-copy',
    action: 'duplicate',
    value: 'duplicate',
  },
  {
    label: t('CALL_MENUS.PAGE.DELETE'),
    icon: 'i-lucide-trash-2',
    action: 'delete',
    value: 'delete',
  },
]);

const closeMenu = () => {
  isMenuOpen.value = false;
};

const onMenuAction = ({ action }) => {
  closeMenu();
  emit('action', action);
};
</script>

<template>
  <div
    class="flex items-center justify-between gap-3 py-4 cursor-pointer sm:gap-4"
    role="button"
    tabindex="0"
    data-test-id="call-menus-row"
    @click="emit('open')"
    @keydown.self.enter="emit('open')"
    @keydown.self.space.prevent="emit('open')"
  >
    <div class="flex items-center min-w-0 gap-3">
      <span
        class="hidden border rounded-xl shadow-sm sm:grid size-10 shrink-0 place-items-center bg-n-alpha-3 border-n-strong ring ring-n-solid-1"
      >
        <span class="i-lucide-list-tree size-5 text-n-slate-11" />
      </span>
      <div class="flex flex-col min-w-0 gap-1">
        <span class="min-w-0 break-words text-heading-3 text-n-slate-12">
          {{ menu.name }}
        </span>
        <div
          class="flex flex-col min-w-0 sm:flex-row sm:flex-wrap sm:items-center gap-x-2 gap-y-1 text-body-main text-n-slate-11"
        >
          <span data-test-id="call-menus-row-count">
            {{
              t(
                'CALL_MENUS.PAGE.OPTIONS_COUNT',
                { n: optionsCount },
                optionsCount
              )
            }}
          </span>
          <div class="hidden w-px h-3 rounded-lg sm:block bg-n-strong" />
          <span
            class="min-w-0 max-w-full break-words"
            data-test-id="call-menus-row-inboxes"
          >
            {{
              inboxNames
                ? t('CALL_MENUS.PAGE.USED_IN', { inboxes: inboxNames })
                : t('CALL_MENUS.PAGE.NOT_IN_USE')
            }}
          </span>
        </div>
      </div>
    </div>
    <div class="shrink-0" @click.stop @keydown.stop>
      <div v-on-click-outside="closeMenu" class="relative">
        <Button
          icon="i-lucide-ellipsis-vertical"
          color="slate"
          size="sm"
          variant="ghost"
          :aria-label="t('CALL_MENUS.PAGE.MORE', { name: menu.name })"
          :aria-expanded="isMenuOpen"
          data-test-id="call-menus-row-more"
          @click="isMenuOpen = !isMenuOpen"
        />
        <DropdownMenu
          v-if="isMenuOpen"
          :menu-items="menuItems"
          class="mt-1 top-full min-w-44 ltr:right-0 rtl:left-0"
          data-test-id="call-menus-row-menu"
          @action="onMenuAction"
        />
      </div>
    </div>
  </div>
</template>
