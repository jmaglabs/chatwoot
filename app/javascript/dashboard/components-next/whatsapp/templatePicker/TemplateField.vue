<script setup>
import { useId } from 'vue';

// A field of a template. It grows with the text, so a long one is read in full,
// but it is still one line: Meta refuses a value with line breaks or tabs.
defineProps({
  label: { type: String, default: '' },
  placeholder: { type: String, default: '' },
});

defineOptions({ inheritAttrs: false });

const value = defineModel({ type: String, default: '' });
const id = useId();

const BREAKS = /[\t\n\v\f\r\u2028\u2029]+/;

const toOneLine = text =>
  text
    .split(BREAKS)
    .map(part => part.trim())
    .filter(Boolean)
    .join(' ');

// The field may get a break in other ways, such as text dropped on it.
const onInput = ({ target }) => {
  if (BREAKS.test(target.value)) target.value = toOneLine(target.value);
  value.value = target.value;
};

const onPaste = event => {
  const text = event.clipboardData?.getData('text/plain') || '';
  if (!BREAKS.test(text)) return;

  event.preventDefault();
  const field = event.target;
  const line = toOneLine(text);
  // Typed by the browser, so undo works; it sends the input event by itself.
  if (document.execCommand?.('insertText', false, line)) return;
  field.setRangeText(line, field.selectionStart, field.selectionEnd, 'end');
  value.value = field.value;
};

// Some phone keyboards break the line without an Enter key press.
const onBeforeInput = event => {
  if (['insertLineBreak', 'insertParagraph'].includes(event.inputType)) {
    event.preventDefault();
  }
};
</script>

<template>
  <div class="flex flex-col min-w-0 gap-1">
    <label :for="id" class="mb-0.5 text-heading-3 text-n-slate-12">
      {{ label }}
    </label>
    <!-- The hidden copy of the text gives the height to the field over it. -->
    <div class="grid min-w-0 text-sm leading-5 [&>*]:[grid-area:1/1]">
      <div
        aria-hidden="true"
        class="invisible min-w-0 px-3 py-2.5 whitespace-pre-wrap [overflow-wrap:anywhere]"
      >
        {{ `${value || placeholder}\u200b` }}
      </div>
      <textarea
        :id="id"
        v-bind="$attrs"
        :value="value"
        :placeholder="placeholder"
        rows="1"
        class="block w-full min-w-0 h-full !min-h-0 !px-3 !py-2.5 !m-0 overflow-hidden resize-none reset-base text-sm leading-5 [overflow-wrap:anywhere] rounded-lg border-none outline outline-1 -outline-offset-1 outline-n-weak hover:outline-n-slate-6 focus:outline-n-brand bg-n-alpha-black2 text-n-slate-12 placeholder:text-n-slate-10"
        @input="onInput"
        @paste="onPaste"
        @beforeinput="onBeforeInput"
      />
    </div>
  </div>
</template>
