<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { copyTextToClipboard } from 'shared/helpers/clipboard';
import { isHttpLink } from './templateHelper';

// Footer and buttons of a WhatsApp template. For the agent the buttons are only a
// picture of what the customer sees: links open and codes are copied, the rest does nothing.
const props = defineProps({
  preview: { type: Object, required: true },
});
const { t } = useI18n();

const ICONS = {
  url: 'i-lucide-external-link',
  copy_code: 'i-lucide-copy',
  phone: 'i-lucide-phone',
  call: 'i-lucide-phone',
  flow: 'i-lucide-clipboard-list',
  order: 'i-lucide-receipt',
  quick_reply: 'i-lucide-reply',
};

const buttons = computed(() =>
  (props.preview.buttons ?? []).map(button => {
    const base = {
      type: button.type,
      text: button.text || t('WHATSAPP_TEMPLATES.MESSAGE.BUTTON'),
      icon: ICONS[button.type] ?? 'i-lucide-square-mouse-pointer',
    };
    if (button.type === 'url' && isHttpLink(button.url)) {
      return {
        ...base,
        tag: 'a',
        attrs: {
          href: button.url,
          target: '_blank',
          rel: 'noopener noreferrer',
          title: button.url,
        },
      };
    }
    if (button.type === 'copy_code' && button.code) {
      return {
        ...base,
        tag: 'button',
        code: button.code,
        attrs: { type: 'button', title: button.code },
      };
    }
    return {
      ...base,
      tag: 'div',
      attrs: {
        title: button.phone || t('WHATSAPP_TEMPLATES.MESSAGE.CUSTOMER_ONLY'),
      },
    };
  })
);

const onClick = async ({ code }) => {
  if (!code) return;
  try {
    await copyTextToClipboard(code);
    useAlert(t('WHATSAPP_TEMPLATES.MESSAGE.CODE_COPIED'));
  } catch {
    // Clipboard blocked by the browser: nothing else to do here.
  }
};
</script>

<template>
  <div
    v-if="preview.footer || buttons.length"
    class="flex flex-col min-w-0 gap-3"
  >
    <p
      v-if="preview.footer"
      class="mb-0 text-xs text-n-slate-11 [overflow-wrap:anywhere]"
      data-template-footer
    >
      {{ preview.footer }}
    </p>
    <div v-if="buttons.length" class="flex flex-col gap-2">
      <component
        :is="button.tag"
        v-for="(button, index) in buttons"
        :key="index"
        v-bind="button.attrs"
        class="flex items-center justify-center w-full min-w-0 gap-2 px-3 py-2 text-sm font-medium transition-colors rounded-lg bg-n-solid-1 text-n-slate-12 outline outline-1 outline-offset-[-1px] outline-n-weak"
        :class="{ 'hover:bg-n-alpha-2': button.tag !== 'div' }"
        :data-template-button="button.type"
        @click="onClick(button)"
      >
        <span :class="button.icon" class="size-4 shrink-0" />
        <span class="min-w-0 text-center [overflow-wrap:anywhere]">
          {{ button.text }}
        </span>
      </component>
    </div>
  </div>
</template>
