<script setup>
import { ref, computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useUISettings } from 'dashboard/composables/useUISettings';
import { isMacOS } from 'dashboard/composables/utils/useKbd';
import { areFunctionKeysEnabled } from 'dashboard/helper/functionKeys';
import {
  PLATFORMS,
  SHORTCUT_KEYS,
  SHORTCUT_SECTIONS,
  keyName,
} from './constants';
import Hotkey from 'dashboard/components/base/Hotkey.vue';

defineProps({ show: Boolean });
defineEmits(['close']);

const { t } = useI18n();
const { uiSettings } = useUISettings();

// Shows the keys of the computer in use; the person can switch to see the
// other one (e.g. Mac at home, Windows at work).
const platform = ref(isMacOS() ? PLATFORMS.MAC : PLATFORMS.WINDOWS);
const platformOptions = [PLATFORMS.WINDOWS, PLATFORMS.MAC];
const isMac = computed(() => platform.value === PLATFORMS.MAC);

const functionKeysEnabled = computed(() =>
  areFunctionKeysEnabled(uiSettings.value)
);

const sections = SHORTCUT_SECTIONS.map(id => ({
  id,
  shortcuts: SHORTCUT_KEYS.filter(shortcut => shortcut.section === id),
}));
</script>

<template>
  <woot-modal :show="show" size="medium" :on-close="() => $emit('close')">
    <div class="flex flex-col h-auto overflow-auto">
      <woot-modal-header
        :header-title="$t('SIDEBAR_ITEMS.KEYBOARD_SHORTCUTS')"
      />
      <div class="flex flex-col gap-6 px-5 pb-8 mt-4 sm:px-8">
        <div class="flex flex-col gap-3">
          <div
            class="flex flex-wrap items-center gap-2"
            role="group"
            :aria-label="t('KEYBOARD_SHORTCUTS.PLATFORM.LABEL')"
          >
            <span class="text-xs text-n-slate-11">
              {{ t('KEYBOARD_SHORTCUTS.PLATFORM.LABEL') }}
            </span>
            <div class="inline-flex p-0.5 rounded-lg bg-n-alpha-2">
              <button
                v-for="option in platformOptions"
                :key="option"
                type="button"
                :data-testid="`platform-${option}`"
                :aria-pressed="platform === option"
                class="px-3 py-1 text-xs font-medium rounded-md transition-colors"
                :class="
                  platform === option
                    ? 'bg-n-solid-1 text-n-slate-12 shadow-sm'
                    : 'text-n-slate-11 hover:text-n-slate-12'
                "
                @click="platform = option"
              >
                {{ t(`KEYBOARD_SHORTCUTS.PLATFORM.${option.toUpperCase()}`) }}
              </button>
            </div>
          </div>
          <div
            data-testid="shortcuts-intro"
            class="flex flex-col gap-1 text-xs leading-5 text-n-slate-11"
          >
            <p class="mb-0">
              {{
                isMac
                  ? t('KEYBOARD_SHORTCUTS.INTRO.MAC')
                  : t('KEYBOARD_SHORTCUTS.INTRO.WINDOWS')
              }}
            </p>
            <p class="mb-0">{{ t('KEYBOARD_SHORTCUTS.INTRO.TYPING') }}</p>
            <p
              v-if="!functionKeysEnabled"
              data-testid="function-keys-off"
              class="mb-0 text-n-amber-11"
            >
              {{ t('KEYBOARD_SHORTCUTS.FUNCTION_KEYS.OFF_NOTE') }}
            </p>
          </div>
        </div>

        <section
          v-for="section in sections"
          :key="section.id"
          :data-testid="`shortcuts-${section.id}`"
          :aria-labelledby="`shortcuts-title-${section.id}`"
        >
          <h4
            :id="`shortcuts-title-${section.id}`"
            class="mb-3 text-sm font-semibold text-n-slate-12"
          >
            {{ t(`KEYBOARD_SHORTCUTS.SECTIONS.${section.id}`) }}
          </h4>
          <ul class="grid grid-cols-1 p-0 m-0 list-none md:grid-cols-2 gap-x-8">
            <li
              v-for="shortcut in section.shortcuts"
              :key="shortcut.id"
              :data-testid="`shortcut-${shortcut.id}`"
              class="flex items-start justify-between min-w-0 gap-3 py-2 border-b border-n-weak"
              :class="{
                'opacity-60': shortcut.functionKey && !functionKeysEnabled,
              }"
            >
              <div class="min-w-0">
                <p class="mb-0 text-sm break-words text-n-slate-12">
                  {{ t(`KEYBOARD_SHORTCUTS.TITLE.${shortcut.label}`) }}
                </p>
                <p
                  v-if="shortcut.hint"
                  class="mt-0.5 mb-0 text-xs leading-5 text-n-slate-11"
                >
                  {{ t(`KEYBOARD_SHORTCUTS.HINTS.${shortcut.hint}`) }}
                </p>
              </div>
              <div
                class="flex flex-wrap items-center justify-end flex-shrink-0 gap-1"
              >
                <template
                  v-for="(combo, index) in shortcut.combos"
                  :key="index"
                >
                  <span v-if="index > 0" class="text-xs text-n-slate-11">
                    {{ t('KEYBOARD_SHORTCUTS.OR') }}
                  </span>
                  <Hotkey
                    v-for="key in combo"
                    :key="key"
                    custom-class="min-h-[24px] min-w-[28px] key normal-case"
                  >
                    {{ keyName(key, platform) }}
                  </Hotkey>
                </template>
              </div>
            </li>
          </ul>
        </section>
      </div>
    </div>
  </woot-modal>
</template>

<style scoped>
.key {
  @apply py-1.5 px-2 font-semibold text-xs text-n-slate-12 bg-n-slate-4 dark:bg-n-slate-2 shadow border-b-2 rtl:border-l-2 ltr:border-r-2 border-n-strong;
}
</style>
