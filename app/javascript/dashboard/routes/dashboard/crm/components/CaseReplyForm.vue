<script setup>
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import Button from 'dashboard/components-next/button/Button.vue';
import TextArea from 'dashboard/components-next/textarea/TextArea.vue';

// What the team decided about a case. Two options tell the customer, through
// the AI; `block` says why that cannot happen now (a person has the
// conversation, WhatsApp window closed...), and only the other two are left.
const props = defineProps({
  block: { type: Object, default: () => ({}) },
  isSaving: { type: Boolean, default: false },
});
const emit = defineEmits(['submit']);

const OPTIONS = [
  { value: 'done', tellsCustomer: true },
  { value: 'ask_customer', tellsCustomer: true },
  { value: 'escalate', tellsCustomer: false },
  { value: 'close', tellsCustomer: false },
];

const { t } = useI18n();
const outcome = ref('');
const content = ref('');
const token = ref('');

const key = computed(() => outcome.value.toUpperCase());
const isBlocked = option => option.tellsCustomer && !!props.block?.code;
const selected = computed(() =>
  OPTIONS.find(option => option.value === outcome.value)
);
const canSubmit = computed(
  () => !!selected.value && !!content.value.trim() && !props.isSaving
);

// The same token for every try of the same answer: the server counts it once.
watch(
  [outcome, content],
  () => {
    token.value = `${Date.now()}-${Math.random().toString(36).slice(2)}`;
  },
  { immediate: true }
);
watch(
  () => props.block?.code,
  () => {
    if (selected.value && isBlocked(selected.value)) outcome.value = '';
  }
);

const submit = () => {
  if (!canSubmit.value) return;
  emit('submit', {
    outcome: outcome.value,
    content: content.value.trim(),
    request_token: token.value,
  });
};
</script>

<template>
  <form class="flex flex-col gap-4" @submit.prevent="submit">
    <fieldset class="flex flex-col gap-2 p-0 m-0 border-0 min-w-0">
      <legend class="p-0 mb-2 text-heading-3 text-n-slate-12">
        {{ t('CRM_CASES.REPLY.TITLE') }}
      </legend>
      <p
        v-if="block?.code"
        data-testid="case-block"
        class="px-3 py-2 mb-0 text-sm break-words rounded-lg bg-n-amber-3 text-n-slate-12"
      >
        {{ t('CRM_CASES.REPLY.BLOCKED') }} {{ block.message }}
      </p>
      <label
        v-for="option in OPTIONS"
        :key="option.value"
        class="flex items-start gap-3 px-3 py-2.5 mb-0 rounded-lg outline outline-1 -outline-offset-1"
        :class="[
          outcome === option.value
            ? 'outline-n-brand bg-n-alpha-1'
            : 'outline-n-strong',
          isBlocked(option)
            ? 'opacity-60 cursor-not-allowed'
            : 'cursor-pointer hover:bg-n-alpha-1',
        ]"
      >
        <input
          v-model="outcome"
          type="radio"
          name="case-outcome"
          class="mt-1 mb-0 shrink-0"
          :value="option.value"
          :disabled="isBlocked(option) || isSaving"
        />
        <span class="flex flex-col min-w-0 gap-0.5">
          <span class="text-sm font-medium break-words text-n-slate-12">
            {{ t(`CRM_CASES.REPLY.OPTIONS.${option.value.toUpperCase()}`) }}
          </span>
          <span class="text-sm font-normal break-words text-n-slate-11">
            {{ t(`CRM_CASES.REPLY.HELP.${option.value.toUpperCase()}`) }}
          </span>
        </span>
      </label>
    </fieldset>
    <template v-if="selected">
      <TextArea
        v-model="content"
        :label="t(`CRM_CASES.REPLY.CONTENT.${key}`)"
        :max-length="4000"
        show-character-count
        auto-height
        min-height="6rem"
        :disabled="isSaving"
      />
      <Button
        type="submit"
        class="self-start"
        data-testid="case-submit"
        :disabled="!canSubmit"
        :is-loading="isSaving"
        :label="t(`CRM_CASES.REPLY.SUBMIT.${key}`)"
      />
    </template>
  </form>
</template>
