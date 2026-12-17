<script setup>
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import { CHOICE_TYPES } from './blocks';

// Approximate look of the Flow on the phone, drawn from the editor model on
// every change (no call to Meta). The footer button walks through the pages.
const props = defineProps({
  model: { type: Object, required: true },
  activeKey: { type: String, default: '' },
});

const emit = defineEmits(['select']);

const { t } = useI18n();
const currentKey = ref(props.activeKey);
const isFinished = ref(false);

watch(
  () => props.activeKey,
  key => {
    currentKey.value = key;
    isFinished.value = false;
  }
);

const screens = computed(() => props.model.screens || []);
const index = computed(() => {
  const found = screens.value.findIndex(s => s.key === currentKey.value);
  return found === -1 ? 0 : found;
});
const screen = computed(() => screens.value[index.value] || null);
const isLast = computed(() => index.value === screens.value.length - 1);

const go = target => {
  const next = screens.value[target];
  if (!next) return;
  currentKey.value = next.key;
  emit('select', next.key);
};

const onFooter = () => {
  if (isLast.value) isFinished.value = true;
  else go(index.value + 1);
};

const onBack = () => {
  if (isFinished.value) isFinished.value = false;
  else go(index.value - 1);
};

const restart = () => {
  isFinished.value = false;
  go(0);
};

const imageSrc = block => {
  const type = block.src.startsWith('iVBOR') ? 'png' : 'jpeg';
  return `data:image/${type};base64,${block.src}`;
};

const labelText = block => {
  const label = block.label || t(`WHATSAPP_FLOWS.BUILDER.BLOCKS.${block.type}`);
  return block.required || block.type === 'optIn'
    ? label
    : t('WHATSAPP_FLOWS.BUILDER.PREVIEW.OPTIONAL', { label });
};

const isInput = block =>
  ['shortText', 'email', 'phone', 'number', 'date'].includes(block.type);
const inputIcon = {
  email: 'i-lucide-at-sign',
  phone: 'i-lucide-phone',
  number: 'i-lucide-hash',
  date: 'i-lucide-calendar',
};
</script>

<template>
  <div
    class="mx-auto flex h-[560px] w-full max-w-[300px] flex-col overflow-hidden rounded-[2rem] border-[6px] border-n-slate-12 bg-n-alpha-black2 shadow-lg"
    data-test-id="flow-phone-preview"
  >
    <div class="flex items-center gap-2 bg-n-solid-1 px-3 py-3">
      <button
        v-if="index > 0 || isFinished"
        type="button"
        class="flex size-6 items-center justify-center rounded-full text-n-slate-12 hover:bg-n-alpha-2"
        :aria-label="t('WHATSAPP_FLOWS.BUILDER.PREVIEW.BACK')"
        @click="onBack"
      >
        <Icon icon="i-lucide-arrow-left" class="size-4 flex-shrink-0" />
      </button>
      <Icon
        v-else
        icon="i-lucide-x"
        class="size-4 flex-shrink-0 text-n-slate-12"
      />
      <span
        class="min-w-0 flex-1 break-words text-sm font-semibold leading-tight text-n-slate-12"
        data-test-id="flow-phone-preview-title"
      >
        {{ screen?.title || t('WHATSAPP_FLOWS.BUILDER.PREVIEW.NO_TITLE') }}
      </span>
      <span class="text-[11px] text-n-slate-10">
        {{ index + 1 }}/{{ screens.length }}
      </span>
    </div>

    <div
      v-if="isFinished"
      class="flex flex-1 flex-col items-center justify-center gap-3 bg-n-solid-1 p-6 text-center"
    >
      <Icon icon="i-lucide-circle-check" class="size-10 text-n-teal-9" />
      <p class="text-sm text-n-slate-12">
        {{ t('WHATSAPP_FLOWS.BUILDER.PREVIEW.FINISHED') }}
      </p>
      <button
        type="button"
        class="text-sm font-medium text-n-blue-11 hover:underline"
        @click="restart"
      >
        {{ t('WHATSAPP_FLOWS.BUILDER.PREVIEW.RESTART') }}
      </button>
    </div>

    <template v-else-if="screen">
      <div
        class="flex flex-1 flex-col gap-4 overflow-y-auto bg-n-solid-1 px-4 py-4"
      >
        <p
          v-if="!screen.blocks.length"
          class="text-center text-xs text-n-slate-10"
        >
          {{ t('WHATSAPP_FLOWS.BUILDER.PREVIEW.EMPTY_PAGE') }}
        </p>
        <template v-for="block in screen.blocks" :key="block.key">
          <p
            v-if="block.type === 'heading'"
            class="break-words text-lg font-bold leading-snug text-n-slate-12"
          >
            {{ block.text || t('WHATSAPP_FLOWS.BUILDER.BLOCKS.heading') }}
          </p>
          <p
            v-else-if="block.type === 'text'"
            class="whitespace-pre-line break-words text-sm text-n-slate-12"
          >
            {{ block.text || t('WHATSAPP_FLOWS.BUILDER.BLOCKS.text') }}
          </p>
          <div v-else-if="block.type === 'image'" class="flex justify-center">
            <img
              v-if="block.src"
              :src="imageSrc(block)"
              :alt="block.altText"
              class="max-h-[160px] max-w-full rounded-lg object-contain"
            />
            <div
              v-else
              class="flex h-24 w-full items-center justify-center rounded-lg bg-n-alpha-2 text-n-slate-10"
            >
              <Icon icon="i-lucide-image" class="size-6 flex-shrink-0" />
            </div>
          </div>
          <div v-else-if="isInput(block)" class="flex flex-col gap-1">
            <div
              class="flex items-center gap-2 rounded-lg border border-n-strong px-3 py-2.5"
            >
              <span class="min-w-0 flex-1 break-words text-sm text-n-slate-10">
                {{ labelText(block) }}
              </span>
              <Icon
                v-if="inputIcon[block.type]"
                :icon="inputIcon[block.type]"
                class="size-4 flex-shrink-0 text-n-slate-10"
              />
            </div>
            <span v-if="block.helper" class="px-1 text-xs text-n-slate-10">
              {{ block.helper }}
            </span>
          </div>
          <div
            v-else-if="block.type === 'longText'"
            class="flex flex-col gap-1"
          >
            <div class="h-20 rounded-lg border border-n-strong px-3 py-2.5">
              <span class="text-sm text-n-slate-10">
                {{ labelText(block) }}
              </span>
            </div>
            <span v-if="block.helper" class="px-1 text-xs text-n-slate-10">
              {{ block.helper }}
            </span>
          </div>
          <div
            v-else-if="CHOICE_TYPES.includes(block.type)"
            class="flex flex-col gap-2"
          >
            <span class="break-words text-sm font-medium text-n-slate-12">
              {{ labelText(block) }}
            </span>
            <span v-if="block.helper" class="text-xs text-n-slate-10">
              {{ block.helper }}
            </span>
            <div
              v-for="(option, optionIndex) in block.options"
              :key="option.key"
              class="flex items-center gap-3 text-sm text-n-slate-12"
            >
              <span
                class="size-4 flex-shrink-0 border-2 border-n-slate-9"
                :class="
                  block.type === 'singleChoice' ? 'rounded-full' : 'rounded'
                "
              />
              <span class="min-w-0 break-words">
                {{
                  option.title ||
                  t('WHATSAPP_FLOWS.BUILDER.FIELDS.OPTION_PLACEHOLDER', {
                    number: optionIndex + 1,
                  })
                }}
              </span>
            </div>
          </div>
          <div
            v-else-if="block.type === 'optIn'"
            class="flex items-start gap-3 text-sm text-n-slate-12"
          >
            <span
              class="mt-0.5 size-4 flex-shrink-0 rounded border-2 border-n-slate-9"
            />
            <span class="min-w-0 break-words">{{ labelText(block) }}</span>
          </div>
        </template>
      </div>
      <div class="bg-n-solid-1 px-4 pb-4 pt-2">
        <button
          type="button"
          class="w-full break-words rounded-full bg-n-teal-9 px-4 py-2.5 text-sm font-medium text-white"
          data-test-id="flow-phone-preview-footer"
          @click="onFooter"
        >
          {{
            screen.footerLabel || t('WHATSAPP_FLOWS.BUILDER.PREVIEW.NO_FOOTER')
          }}
        </button>
      </div>
    </template>
  </div>
</template>
