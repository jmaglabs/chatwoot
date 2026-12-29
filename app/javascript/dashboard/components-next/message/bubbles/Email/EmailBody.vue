<script setup>
import { computed, ref } from 'vue';
import { Letter } from 'vue-letter';
import { allowedCssProperties } from 'lettersanitizer';

import Icon from 'next/icon/Icon.vue';
import { EmailQuoteExtractor } from 'dashboard/helper/emailQuoteExtractor.js';

// Safe rendering of an email body with the quoted history collapsed behind a
// toggle. Shared by the conversation email bubble and the Webmail mailbox.
const props = defineProps({
  html: { type: String, default: '' },
  text: { type: String, default: '' },
  isForwarded: { type: Boolean, default: false },
  // Changes force <Letter> to re-render (e.g. original vs translated).
  renderKey: { type: String, default: 'original' },
  // The images of the email come inside its own HTML (data:).
  allowInlineImages: { type: Boolean, default: false },
});

const showQuotedMessage = ref(false);

const letterCssProperties = [
  ...allowedCssProperties,
  'transform',
  'transform-origin',
];

// Undefined keeps the default of <Letter>.
const allowedSchemas = computed(() =>
  props.allowInlineImages ? ['http', 'https', 'mailto', 'data'] : undefined
);

const unquotedHTML = computed(() =>
  props.isForwarded ? props.html : EmailQuoteExtractor.extractQuotes(props.html)
);

const hasQuotedMessage = computed(
  () => !props.isForwarded && EmailQuoteExtractor.hasQuotes(props.html)
);
</script>

<template>
  <Letter
    v-if="showQuotedMessage"
    :key="`letter-quoted-${renderKey}`"
    class-name="prose prose-bubble !max-w-none letter-render"
    :allowed-css-properties="letterCssProperties"
    :allowed-schemas="allowedSchemas"
    :html="html"
    :text="text"
  />
  <Letter
    v-else
    :key="`letter-unquoted-${renderKey}`"
    class-name="prose prose-bubble !max-w-none letter-render"
    :html="unquotedHTML"
    :allowed-css-properties="letterCssProperties"
    :allowed-schemas="allowedSchemas"
    :text="text"
  />
  <button
    v-if="hasQuotedMessage"
    type="button"
    class="text-n-slate-11 px-1 leading-none text-sm bg-n-alpha-black2 text-center flex items-center gap-1 mt-2"
    :aria-expanded="showQuotedMessage"
    @click="showQuotedMessage = !showQuotedMessage"
  >
    <template v-if="showQuotedMessage">
      {{ $t('CHAT_LIST.HIDE_QUOTED_TEXT') }}
    </template>
    <template v-else>
      {{ $t('CHAT_LIST.SHOW_QUOTED_TEXT') }}
    </template>
    <Icon
      :icon="
        showQuotedMessage ? 'i-lucide-chevron-up' : 'i-lucide-chevron-down'
      "
    />
  </button>
</template>

<style lang="scss">
// Tailwind resets break the rendering of google drive link in Gmail messages
// This fixes it using https://developer.mozilla.org/en-US/docs/Web/CSS/Attribute_selectors

.letter-render [class*='gmail_drive_chip'] {
  box-sizing: initial;
  @apply bg-n-slate-4 border-n-slate-6 rounded-md !important;

  a {
    @apply text-n-slate-12 !important;

    img {
      display: inline-block;
    }
  }
}

// Email clients (Gmail, Outlook) hardcode dir="ltr" on wrapper elements.
// In RTL apps this forces email content LTR regardless of actual text.
[dir='rtl'] .letter-render [dir='ltr'] {
  direction: inherit;
}
</style>
