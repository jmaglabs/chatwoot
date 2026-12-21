<script setup>
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import { fillVariables, formattedParts, isMediaFormat } from '../templateForm';

// How the template shows in WhatsApp, for the form and for a saved template
// (formFromTemplate). Variables take their examples.
const props = defineProps({
  form: { type: Object, required: true },
  mediaUrl: { type: String, default: '' },
  mediaName: { type: String, default: '' },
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
};
const BUTTON_ICONS = {
  QUICK_REPLY: 'i-lucide-reply',
  URL: 'i-lucide-external-link',
  PHONE_NUMBER: 'i-lucide-phone',
  COPY_CODE: 'i-lucide-copy',
};

const isAuthentication = computed(
  () => props.form.category === 'AUTHENTICATION'
);
const mediaFormat = computed(() => {
  const { format } = props.form.header;
  return !isAuthentication.value && isMediaFormat(format) ? format : '';
});

const mediaFailed = ref(false);
watch(
  () => props.mediaUrl,
  () => {
    mediaFailed.value = false;
  }
);
const showImage = computed(
  () => mediaFormat.value === 'IMAGE' && props.mediaUrl && !mediaFailed.value
);

const headerText = computed(() => {
  const { format, text, example } = props.form.header;
  return !isAuthentication.value && format === 'TEXT'
    ? fillVariables(text, [example])
    : '';
});

const bodyText = computed(() => {
  const { body } = props.form;
  if (!isAuthentication.value) return fillVariables(body.text, body.examples);

  return [
    t('WHATSAPP_TEMPLATE_MGMT.BUBBLE.AUTH_CODE'),
    body.add_security_recommendation &&
      t('WHATSAPP_TEMPLATE_MGMT.BUBBLE.AUTH_SECURITY'),
  ]
    .filter(Boolean)
    .join(' ');
});

const footerText = computed(() => {
  const { footer } = props.form;
  if (!isAuthentication.value) return footer.text;

  const count = footer.code_expiration_minutes;
  return count
    ? t('WHATSAPP_TEMPLATE_MGMT.BUBBLE.AUTH_EXPIRATION', { count })
    : '';
});

const copyCodeButton = () => ({
  icon: BUTTON_ICONS.COPY_CODE,
  label: t('WHATSAPP_TEMPLATE_MGMT.BUBBLE.COPY_CODE'),
});

const buttons = computed(() => {
  if (isAuthentication.value) return [copyCodeButton()];
  if (props.form.call_permission) {
    return [
      {
        icon: 'i-lucide-list',
        label: t('WHATSAPP_TEMPLATE_MGMT.BUBBLE.CALL_PERMISSION_ACTION'),
      },
    ];
  }

  // Meta puts the quick replies first.
  const quickReplies = props.form.buttons.filter(
    button => button.type === 'QUICK_REPLY'
  );
  const others = props.form.buttons.filter(
    button => button.type !== 'QUICK_REPLY'
  );
  return [...quickReplies, ...others].map(button =>
    button.type === 'COPY_CODE'
      ? copyCodeButton()
      : {
          icon: BUTTON_ICONS[button.type],
          label:
            button.text ||
            t(`WHATSAPP_TEMPLATE_MGMT.FORM.BUTTON_TYPES.${button.type}`),
        }
  );
});

const isEmptyBody = computed(() => !bodyText.value.trim());
const bodyParts = computed(() => formattedParts(bodyText.value));
</script>

<template>
  <div
    class="w-full p-4 rounded-xl bg-[#efeae2] dark:bg-[#0b141a] border border-n-weak"
    data-test-id="template-bubble"
  >
    <div
      class="w-full max-w-80 overflow-hidden rounded-lg rounded-ss-none shadow-sm bg-white text-[#111b21] dark:bg-[#202c33] dark:text-[#e9edef]"
    >
      <div class="flex flex-col gap-1.5 p-2.5">
        <img
          v-if="showImage"
          :src="mediaUrl"
          :alt="t('WHATSAPP_TEMPLATE_MGMT.BUBBLE.SAMPLE_IMAGE')"
          class="object-cover w-full rounded-md max-h-44"
          @error="mediaFailed = true"
        />
        <div
          v-else-if="mediaFormat"
          class="flex flex-col items-center justify-center gap-1.5 px-3 py-6 text-center rounded-md bg-black/5 dark:bg-white/10"
          data-test-id="template-bubble-media"
        >
          <Icon :icon="MEDIA_ICONS[mediaFormat]" class="size-7 opacity-70" />
          <span class="max-w-full text-xs [overflow-wrap:anywhere]">
            {{
              mediaName ||
              t(`WHATSAPP_TEMPLATE_MGMT.BUBBLE.SAMPLE_${mediaFormat}`)
            }}
          </span>
        </div>
        <p
          v-if="headerText"
          class="mb-0 text-sm font-semibold break-words"
          data-test-id="template-bubble-header"
        >
          {{ headerText }}
        </p>
        <p
          v-if="isEmptyBody"
          class="mb-0 text-sm italic text-[#54656f] dark:text-[#aebac1]"
        >
          {{ t('WHATSAPP_TEMPLATE_MGMT.BUBBLE.EMPTY') }}
        </p>
        <!-- eslint-disable vue/singleline-html-element-content-newline -->
        <p
          v-else
          class="mb-0 text-sm break-words whitespace-pre-wrap"
          data-test-id="template-bubble-body"
        >
          <span
            v-for="(part, index) in bodyParts"
            :key="index"
            :class="PART_CLASSES[part.style]"
            >{{ part.text }}</span
          >
        </p>
        <!-- eslint-enable vue/singleline-html-element-content-newline -->
        <p
          v-if="footerText"
          class="mb-0 text-xs break-words text-[#54656f] dark:text-[#aebac1]"
          data-test-id="template-bubble-footer"
        >
          {{ footerText }}
        </p>
        <p
          v-if="form.call_permission && !isAuthentication"
          class="flex items-center gap-2 mt-1 mb-0 text-sm font-semibold"
          data-test-id="template-bubble-call-permission"
        >
          <Icon icon="i-lucide-phone" class="shrink-0 size-4" />
          <span class="min-w-0 break-words">
            {{ t('WHATSAPP_TEMPLATE_MGMT.BUBBLE.CALL_PERMISSION_TITLE') }}
          </span>
        </p>
      </div>
      <div
        v-for="(button, index) in buttons"
        :key="index"
        class="flex items-center justify-center gap-2 px-3 py-2.5 text-sm font-medium text-center border-t border-black/10 text-[#007a5a] dark:border-white/10 dark:text-[#53bdeb]"
        data-test-id="template-bubble-button"
      >
        <Icon :icon="button.icon" class="shrink-0 size-4" />
        <span class="min-w-0 break-words">{{ button.label }}</span>
      </div>
    </div>
  </div>
</template>
