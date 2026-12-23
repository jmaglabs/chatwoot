<script setup>
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { copyTextToClipboard } from 'shared/helpers/clipboard';
import Button from 'dashboard/components-next/button/Button.vue';

// A label and its value in "Ver detalhes da mensagem". With `copy`, the value
// is a technical id: long ids show the start and the end (the full id opens on
// click and is always the one copied). Without a value, the row shows "—".
const props = defineProps({
  label: { type: String, required: true },
  value: { type: [String, Number], default: null },
  copy: { type: Boolean, default: false },
  hint: { type: String, default: '' },
  testId: { type: String, default: '' },
  copyTestId: { type: String, default: '' },
});

const { t } = useI18n();
const showFull = ref(false);

const MAX_ID_LENGTH = 28;

const text = computed(() =>
  props.value === null || props.value === undefined ? '' : String(props.value)
);
const isLong = computed(() => props.copy && text.value.length > MAX_ID_LENGTH);
const shown = computed(() => {
  if (!isLong.value || showFull.value) return text.value;
  return `${text.value.slice(0, 14)}…${text.value.slice(-8)}`;
});

async function copyValue() {
  try {
    await copyTextToClipboard(text.value);
    useAlert(t('MESSAGE_DETAILS.COPIED'));
  } catch {
    // The value stays visible in the dialog.
  }
}
</script>

<template>
  <div
    class="grid min-w-0 grid-cols-1 gap-x-4 gap-y-0.5 sm:grid-cols-[minmax(0,10rem)_minmax(0,1fr)]"
  >
    <dt class="text-xs leading-5 text-n-slate-11 sm:text-sm">
      {{ label }}
    </dt>
    <dd class="flex items-start min-w-0 gap-1 m-0">
      <div class="flex flex-col flex-1 min-w-0">
        <slot>
          <template v-if="text && copy">
            <button
              v-if="isLong"
              type="button"
              class="p-0 font-mono text-sm leading-5 bg-transparent border-0 cursor-pointer text-start text-n-slate-12 [overflow-wrap:anywhere] hover:underline"
              :title="showFull ? t('MESSAGE_DETAILS.SHOW_SHORT_ID') : text"
              :aria-label="
                showFull
                  ? t('MESSAGE_DETAILS.SHOW_SHORT_ID')
                  : t('MESSAGE_DETAILS.SHOW_FULL_ID')
              "
              :aria-expanded="showFull"
              :data-test-id="testId || undefined"
              :data-full="text"
              @click="showFull = !showFull"
            >
              {{ shown }}
            </button>
            <code
              v-else
              class="font-mono text-sm leading-5 bg-transparent text-n-slate-12 [overflow-wrap:anywhere]"
              :data-test-id="testId || undefined"
              >{{ text }}</code
            >
          </template>
          <span
            v-else-if="text"
            class="text-sm leading-5 break-words text-n-slate-12"
            :data-test-id="testId || undefined"
          >
            {{ text }}
          </span>
          <span
            v-else
            class="text-sm leading-5 text-n-slate-10"
            :data-test-id="testId || undefined"
          >
            {{ t('MESSAGE_DETAILS.EMPTY') }}
          </span>
        </slot>
        <span v-if="hint" class="text-xs leading-4 text-n-slate-10">
          {{ hint }}
        </span>
      </div>
      <Button
        v-if="copy && text"
        v-tooltip="t('MESSAGE_DETAILS.COPY')"
        :aria-label="`${t('MESSAGE_DETAILS.COPY')}: ${label}`"
        xs
        ghost
        slate
        type="button"
        icon="i-lucide-copy"
        class="flex-shrink-0 -mt-0.5"
        :data-test-id="copyTestId || undefined"
        @click="copyValue"
      />
    </dd>
  </div>
</template>
