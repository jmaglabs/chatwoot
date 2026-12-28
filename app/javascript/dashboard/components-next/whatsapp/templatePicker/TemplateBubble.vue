<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import { templateParts, textSegments, variableLabel } from './helpers';

// How the customer gets the template in WhatsApp. Only phrasing elements,
// because the card that shows it is a button.
const props = defineProps({
  template: { type: Object, required: true },
  // Values typed for the variables: { header: {}, body: {} }.
  values: { type: Object, default: () => ({}) },
  mediaName: { type: String, default: '' },
  // Short text and small buttons, for the list.
  compact: { type: Boolean, default: false },
});

const { t } = useI18n();

const PART_CLASSES = {
  bold: 'font-semibold',
  italic: 'italic',
  strike: 'line-through',
  mono: 'font-mono text-xs',
};
const MEDIA_ICONS = {
  IMAGE: 'i-lucide-image',
  VIDEO: 'i-lucide-video',
  DOCUMENT: 'i-lucide-file-text',
  LOCATION: 'i-lucide-map-pin',
};
const BUTTON_ICONS = {
  QUICK_REPLY: 'i-lucide-reply',
  URL: 'i-lucide-external-link',
  PHONE_NUMBER: 'i-lucide-phone',
  COPY_CODE: 'i-lucide-copy',
  OTP: 'i-lucide-copy',
  FLOW: 'i-lucide-clipboard-list',
  REQUEST_CONTACT_INFO: 'i-lucide-contact',
};

const parts = computed(() => templateParts(props.template));
const headerSegments = computed(() =>
  textSegments(parts.value.header, props.values.header)
);
const bodySegments = computed(() => {
  const { body } = parts.value;
  const text = props.compact ? body.replace(/\n\s*\n/g, '\n') : body;
  return textSegments(text, props.values.body);
});
const buttons = computed(() => {
  const list = parts.value.buttons.map(button => ({
    icon: BUTTON_ICONS[button.type?.toUpperCase()] || 'i-lucide-reply',
    label: button.text || t('WHATSAPP_TEMPLATES.MESSAGE.BUTTON'),
  }));
  if (parts.value.callPermission) {
    list.push({
      icon: 'i-lucide-phone',
      label: t('WHATSAPP_TEMPLATE_MGMT.BUBBLE.CALL_PERMISSION_ACTION'),
    });
  }
  return list;
});

const segmentClass = ({ style, variable, text }) => [
  PART_CLASSES[style],
  variable &&
    'px-1 rounded [box-decoration-break:clone] [-webkit-box-decoration-break:clone]',
  variable &&
    (text
      ? 'bg-n-teal-3 text-n-teal-12'
      : 'bg-n-blue-3 text-n-blue-11 font-medium'),
];
const segmentText = ({ text, variable }) =>
  text || (variable ? variableLabel(t, variable) : '');
</script>

<template>
  <span
    class="block rounded-lg bg-[#efeae2] dark:bg-[#0b141a]"
    :class="compact ? 'p-2.5' : 'p-3 sm:p-4'"
    data-test-id="template-bubble"
  >
    <span
      class="block w-full max-w-[26rem] overflow-hidden rounded-lg rounded-ss-none shadow-sm bg-white text-[#111b21] dark:bg-[#202c33] dark:text-[#e9edef]"
    >
      <span class="flex flex-col gap-1 px-2.5 py-2">
        <span
          v-if="parts.media"
          class="flex items-center gap-2 px-2 text-xs rounded-md bg-[#0000000d] dark:bg-white/10 text-[#54656f] dark:text-[#aebac1]"
          :class="compact ? 'py-1.5' : 'py-5 justify-center'"
          data-test-id="template-bubble-media"
        >
          <Icon
            :icon="MEDIA_ICONS[parts.media]"
            class="shrink-0"
            :class="compact ? 'size-4' : 'size-5'"
          />
          <span class="min-w-0 [overflow-wrap:anywhere]">
            {{ mediaName || t(`WHATSAPP_TEMPLATES.MESSAGE.${parts.media}`) }}
          </span>
        </span>
        <!-- eslint-disable vue/singleline-html-element-content-newline -->
        <span
          v-if="parts.header"
          class="text-sm font-semibold [overflow-wrap:anywhere]"
          :class="compact ? 'line-clamp-2' : 'block'"
          data-test-id="template-bubble-header"
          ><span
            v-for="(segment, index) in headerSegments"
            :key="index"
            :class="segmentClass(segment)"
            >{{ segmentText(segment) }}</span
          ></span
        >
        <span
          class="text-sm leading-5 whitespace-pre-wrap [overflow-wrap:anywhere]"
          :class="compact ? 'line-clamp-4' : 'block'"
          data-test-id="template-bubble-body"
          ><span
            v-for="(segment, index) in bodySegments"
            :key="index"
            :class="segmentClass(segment)"
            >{{ segmentText(segment) }}</span
          ></span
        >
        <!-- eslint-enable vue/singleline-html-element-content-newline -->
        <span
          v-if="parts.footer"
          class="text-xs [overflow-wrap:anywhere] text-[#54656f] dark:text-[#aebac1]"
          :class="compact ? 'line-clamp-1' : 'block'"
          data-test-id="template-bubble-footer"
        >
          {{ parts.footer }}
        </span>
      </span>
      <span
        v-if="buttons.length"
        class="flex border-t border-[#0000001a] dark:border-white/10 text-[#007a5a] dark:text-[#53bdeb] font-medium"
        :class="
          compact
            ? 'flex-wrap gap-x-3 gap-y-1 px-2.5 py-1.5 text-xs'
            : 'flex-col divide-y divide-[#0000001a] dark:divide-white/10 text-sm'
        "
      >
        <span
          v-for="(button, index) in buttons"
          :key="index"
          class="flex items-center min-w-0 gap-1.5"
          :class="{ 'justify-center px-3 py-2.5': !compact }"
          data-test-id="template-bubble-button"
        >
          <Icon
            :icon="button.icon"
            class="shrink-0"
            :class="compact ? 'size-3.5' : 'size-4'"
          />
          <span class="min-w-0 break-words">{{ button.label }}</span>
        </span>
      </span>
    </span>
  </span>
</template>
