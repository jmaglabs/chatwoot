<script setup>
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import GoogleBusinessAPI from 'dashboard/api/googleBusiness';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import NextButton from 'dashboard/components-next/button/Button.vue';
import RadioCard from 'dashboard/components-next/radioCard/RadioCard.vue';
import TextArea from 'dashboard/components-next/textarea/TextArea.vue';
import { useRequest } from '../useRequest';

const props = defineProps({
  profile: { type: Object, required: true },
});
const emit = defineEmits(['saved']);

const AUTO = 'auto';
const MAX_INSTRUCTIONS = 4000;

const { t } = useI18n();
const { busy, error, request } = useRequest(() =>
  t('GOOGLE_BUSINESS.REQUEST_ERROR')
);

const mode = ref(props.profile.ai_mode);
const instructions = ref(props.profile.ai_instructions || '');
const dialog = ref(null);

const MODES = [
  {
    value: 'off',
    label: () => t('GOOGLE_BUSINESS.AI.MODES.OFF.LABEL'),
    description: () => t('GOOGLE_BUSINESS.AI.MODES.OFF.DESCRIPTION'),
  },
  {
    value: 'suggest',
    label: () => t('GOOGLE_BUSINESS.AI.MODES.SUGGEST.LABEL'),
    description: () => t('GOOGLE_BUSINESS.AI.MODES.SUGGEST.DESCRIPTION'),
  },
  {
    value: AUTO,
    label: () => t('GOOGLE_BUSINESS.AI.MODES.AUTO.LABEL'),
    description: () => t('GOOGLE_BUSINESS.AI.MODES.AUTO.DESCRIPTION'),
  },
];
const fieldId = name => `google-business-ai-${props.profile.id}-${name}`;

const isDraftOf = ({ ai_mode, ai_instructions }) =>
  mode.value !== ai_mode || instructions.value !== (ai_instructions || '');
const hasChanged = computed(() => isDraftOf(props.profile));

// A new reading of the page does not take what is being written.
watch(
  () => props.profile,
  (now, before) => {
    if (isDraftOf(before)) return;
    mode.value = now.ai_mode;
    instructions.value = now.ai_instructions || '';
  }
);

const save = async () => {
  dialog.value?.close();
  await request('save', async () => {
    const { data } = await GoogleBusinessAPI.saveAiSettings(props.profile.id, {
      ai_mode: mode.value,
      ai_instructions: instructions.value,
    });
    emit('saved', data);
    useAlert(t('GOOGLE_BUSINESS.AI.SAVED'));
  });
};
const submit = () => {
  if (!hasChanged.value || busy.value) return;
  if (mode.value === AUTO && props.profile.ai_mode !== AUTO)
    dialog.value?.open();
  else save();
};
</script>

<template>
  <form
    class="flex flex-col min-w-0 gap-3 p-3 rounded-lg bg-n-alpha-1"
    data-testid="google-business-ai-form"
    @submit.prevent="submit"
  >
    <h4 class="mb-0 break-words text-heading-3 text-n-slate-12">
      {{ profile.title }}
    </h4>
    <div
      class="flex flex-col min-w-0 gap-2"
      role="radiogroup"
      :aria-label="t('GOOGLE_BUSINESS.AI.MODES.LABEL', { name: profile.title })"
    >
      <RadioCard
        v-for="option in MODES"
        :id="fieldId(option.value)"
        :key="option.value"
        :name="fieldId('mode')"
        :label="option.label()"
        :description="option.description()"
        :is-active="mode === option.value"
        :data-testid="`google-business-ai-${option.value}`"
        @select="mode = option.value"
      />
    </div>
    <p
      v-if="mode === AUTO"
      role="status"
      class="px-4 py-3 mb-0 break-words rounded-xl bg-n-amber-3 text-n-amber-12 text-body-main"
      data-testid="google-business-ai-warning"
    >
      {{ t('GOOGLE_BUSINESS.AI.WARNING') }}
    </p>
    <TextArea
      :id="fieldId('instructions')"
      v-model="instructions"
      :label="t('GOOGLE_BUSINESS.AI.INSTRUCTIONS.LABEL')"
      :placeholder="t('GOOGLE_BUSINESS.AI.INSTRUCTIONS.PLACEHOLDER')"
      :max-length="MAX_INSTRUCTIONS"
      show-character-count
      auto-height
    />
    <p class="mb-0 break-words text-label-small text-n-slate-11">
      {{ t('GOOGLE_BUSINESS.AI.INSTRUCTIONS.HINT') }}
    </p>
    <p
      v-if="error"
      role="alert"
      class="px-4 py-3 mb-0 break-words rounded-xl bg-n-ruby-3 text-n-ruby-12 text-body-main"
      data-testid="google-business-ai-error"
    >
      {{ error }}
    </p>
    <div>
      <NextButton
        type="submit"
        :label="t('GOOGLE_BUSINESS.AI.SAVE')"
        :is-loading="busy === 'save'"
        :disabled="!hasChanged || !!busy"
        data-testid="google-business-ai-save"
      />
    </div>
    <Dialog
      ref="dialog"
      :title="t('GOOGLE_BUSINESS.AI.CONFIRM.TITLE')"
      :description="
        t('GOOGLE_BUSINESS.AI.CONFIRM.DESCRIPTION', { name: profile.title })
      "
      :confirm-button-label="t('GOOGLE_BUSINESS.AI.CONFIRM.ACTION')"
      @confirm="save"
    />
  </form>
</template>
