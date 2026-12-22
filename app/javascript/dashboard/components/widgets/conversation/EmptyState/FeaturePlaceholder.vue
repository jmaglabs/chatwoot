<script>
import Hotkey from 'dashboard/components/base/Hotkey.vue';
import { getModifierKey } from 'dashboard/composables/utils/useKbd';
import {
  areFunctionKeysEnabled,
  FUNCTION_KEYS,
} from 'dashboard/helper/functionKeys';

export default {
  components: {
    Hotkey,
  },
  props: {
    compact: {
      type: Boolean,
      default: false,
    },
  },
  computed: {
    // Ctrl K on Windows, ⌘ K on a Mac; F1 opens the list (when F keys are on).
    keyShortcuts() {
      const shortcuts = [
        {
          id: 'command_menu',
          keys: [getModifierKey(), 'K'],
          description: this.$t('CONVERSATION.EMPTY_STATE.CMD_BAR'),
        },
      ];
      if (areFunctionKeysEnabled(this.$store?.getters?.getUISettings)) {
        shortcuts.push({
          id: 'shortcuts',
          keys: [FUNCTION_KEYS.SHORTCUTS],
          description: this.$t('CONVERSATION.EMPTY_STATE.KEYBOARD_SHORTCUTS'),
        });
      }
      return shortcuts;
    },
  },
};
</script>

<template>
  <div
    v-if="compact"
    class="flex flex-wrap items-center justify-center gap-x-5 gap-y-1.5 mt-8"
  >
    <div
      v-for="keyShortcut in keyShortcuts"
      :key="keyShortcut.id"
      class="flex items-center gap-1.5 text-xs text-n-slate-10"
    >
      <Hotkey
        custom-class="h-5 px-1.5 gap-1 text-xs text-n-slate-11 outline outline-1 outline-n-weak bg-n-alpha-1"
      >
        {{ keyShortcut.keys.join(' ') }}
      </Hotkey>
      {{ keyShortcut.description }}
    </div>
  </div>
  <div v-else class="flex flex-col gap-2 mt-9">
    <div
      v-for="keyShortcut in keyShortcuts"
      :key="keyShortcut.id"
      class="flex items-center gap-2"
    >
      <div class="flex items-center gap-2">
        <Hotkey
          v-for="key in keyShortcut.keys"
          :key="key"
          custom-class="min-w-[2rem] px-1.5 h-6 text-xs font-medium text-n-slate-12 outline outline-n-container outline-1 bg-n-alpha-3"
        >
          {{ key }}
        </Hotkey>
      </div>
      <span class="text-sm font-medium text-center text-n-slate-12">
        {{ keyShortcut.description }}
      </span>
    </div>
  </div>
</template>
