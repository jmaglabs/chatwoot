<script setup>
import { computed, ref, useId, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import {
  announcementLanguageName,
  callAnnouncement,
} from 'dashboard/helper/whatsappCallAnnouncement';
import Switch from 'dashboard/components-next/switch/Switch.vue';
import Button from 'dashboard/components-next/button/Button.vue';
import Select from 'dashboard/components-next/select/Select.vue';
import TextArea from 'dashboard/components-next/textarea/TextArea.vue';

// "Gravar ligações" and "Transcrever ligações" of a WhatsApp Cloud API inbox.
// Meta plays one announcement to both sides, so the two share the purpose and
// the language. Nothing changes until the administrator saves.
const props = defineProps({
  // What is saved: { record, transcribe, purpose, language }.
  capture: { type: Object, default: () => ({}) },
  languages: { type: Array, default: () => [] },
  isSaving: { type: Boolean, default: false },
  disabled: { type: Boolean, default: false },
});

const emit = defineEmits(['save']);

// Meta's limit for the purpose.
const PURPOSE_LIMIT = 250;
const SWITCHES = [
  { field: 'record', key: 'RECORD' },
  { field: 'transcribe', key: 'TRANSCRIBE' },
];
const NOTES = ['ANNOUNCED', 'PRICE', 'NETWORK', 'KEPT'];

const { t, locale } = useI18n();
const uid = useId();

const draft = ref({});
const showsPurposeError = ref(false);

const saved = computed(() => ({
  record: !!props.capture.record,
  transcribe: !!props.capture.transcribe,
  purpose: props.capture.purpose || '',
  language: props.capture.language || 'pt',
}));
// Saving another step reloads the settings: the draft stays unless what is
// saved here changed.
watch(
  () => JSON.stringify(saved.value),
  () => {
    draft.value = { ...saved.value };
    showsPurposeError.value = false;
  },
  { immediate: true }
);

const isOn = computed(() => draft.value.record || draft.value.transcribe);
// The server saves it like this, so extra spaces alone are not a change.
const purpose = computed(() =>
  (draft.value.purpose || '').trim().replace(/\s+/g, ' ')
);
const isChanged = computed(
  () =>
    JSON.stringify({ ...draft.value, purpose: purpose.value }) !==
    JSON.stringify(saved.value)
);
const purposeError = computed(() =>
  showsPurposeError.value && isOn.value && !purpose.value
    ? t('WHATSAPP_VOICE_CALL.SETTINGS.CAPTURE.PURPOSE_REQUIRED')
    : ''
);
const announcement = computed(() =>
  callAnnouncement({ ...draft.value, purpose: purpose.value })
);
const languageOptions = computed(() =>
  props.languages.map(code => ({
    value: code,
    label: announcementLanguageName(code, locale.value),
  }))
);

const change = (field, value) => {
  draft.value = { ...draft.value, [field]: value };
};

const save = () => {
  showsPurposeError.value = true;
  if (purposeError.value) {
    document.getElementById(`${uid}-purpose`)?.focus();
    return;
  }
  emit('save', { ...draft.value, purpose: purpose.value });
};
</script>

<template>
  <form
    class="flex flex-col w-full gap-4"
    data-test-id="whatsapp-calls-capture"
    @submit.prevent="save"
  >
    <div
      v-for="item in SWITCHES"
      :key="item.field"
      class="flex items-start justify-between gap-4"
    >
      <div class="flex flex-col min-w-0 gap-0.5">
        <span
          :id="`${uid}-${item.field}`"
          class="text-sm font-medium break-words text-n-slate-12"
        >
          {{ t(`WHATSAPP_VOICE_CALL.SETTINGS.CAPTURE.${item.key}`) }}
        </span>
        <span :id="`${uid}-${item.field}-help`" class="break-words">
          {{ t(`WHATSAPP_VOICE_CALL.SETTINGS.CAPTURE.${item.key}_HELP`) }}
        </span>
      </div>
      <Switch
        class="mt-0.5 before:absolute before:-inset-3 before:content-['']"
        :model-value="draft[item.field]"
        :disabled="disabled || isSaving"
        :aria-labelledby="`${uid}-${item.field}`"
        :aria-describedby="`${uid}-${item.field}-help`"
        :data-test-id="`whatsapp-calls-capture-${item.field}`"
        @update:model-value="change(item.field, $event)"
      />
    </div>

    <template v-if="isOn">
      <div class="flex flex-col gap-1">
        <span class="text-sm font-medium text-n-slate-12" aria-hidden="true">
          {{ t('WHATSAPP_VOICE_CALL.SETTINGS.CAPTURE.LANGUAGE') }}
        </span>
        <Select
          class="max-w-full [&>select]:max-w-full"
          :model-value="draft.language"
          :options="languageOptions"
          :disabled="disabled || isSaving"
          :aria-label="t('WHATSAPP_VOICE_CALL.SETTINGS.CAPTURE.LANGUAGE')"
          data-test-id="whatsapp-calls-capture-language"
          @update:model-value="change('language', $event)"
        />
      </div>

      <div class="flex flex-col gap-1">
        <TextArea
          :id="`${uid}-purpose`"
          :model-value="draft.purpose"
          :label="t('WHATSAPP_VOICE_CALL.SETTINGS.CAPTURE.PURPOSE')"
          :placeholder="
            t('WHATSAPP_VOICE_CALL.SETTINGS.CAPTURE.PURPOSE_PLACEHOLDER')
          "
          :max-length="PURPOSE_LIMIT"
          :disabled="disabled || isSaving"
          :message-type="purposeError ? 'error' : 'info'"
          show-character-count
          auto-height
          min-height="2.5rem"
          data-test-id="whatsapp-calls-capture-purpose"
          @update:model-value="change('purpose', $event)"
        />
        <p
          v-if="purposeError"
          class="m-0 text-n-ruby-11"
          role="alert"
          data-test-id="whatsapp-calls-capture-error"
        >
          {{ purposeError }}
        </p>
        <p class="m-0">
          {{ t('WHATSAPP_VOICE_CALL.SETTINGS.CAPTURE.PURPOSE_HELP') }}
        </p>
      </div>

      <div
        class="flex flex-col gap-1 p-3 rounded-lg bg-n-alpha-2"
        data-test-id="whatsapp-calls-capture-announcement"
      >
        <span class="text-n-slate-11">
          {{ t('WHATSAPP_VOICE_CALL.SETTINGS.CAPTURE.PREVIEW') }}
        </span>
        <span class="break-words text-n-slate-12">{{ announcement }}</span>
      </div>

      <ul class="flex flex-col gap-1.5 m-0 list-disc ltr:pl-5 rtl:pr-5">
        <li v-for="note in NOTES" :key="note" class="break-words">
          {{ t(`WHATSAPP_VOICE_CALL.SETTINGS.CAPTURE.NOTES.${note}`) }}
        </li>
      </ul>
    </template>

    <div
      v-if="!disabled && (isOn || isChanged)"
      class="flex flex-wrap items-center gap-3"
    >
      <Button
        type="submit"
        sm
        :label="t('WHATSAPP_VOICE_CALL.SETTINGS.CAPTURE.SAVE')"
        :is-loading="isSaving"
        :disabled="isSaving || !isChanged"
        data-test-id="whatsapp-calls-capture-save"
      />
      <span
        v-if="isChanged"
        class="text-n-amber-11"
        data-test-id="whatsapp-calls-capture-unsaved"
      >
        {{ t('WHATSAPP_VOICE_CALL.SETTINGS.CAPTURE.UNSAVED') }}
      </span>
    </div>
  </form>
</template>
