<script setup>
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import {
  setContactAiBlock,
  useContactAiBlock,
} from 'dashboard/composables/useContactAiBlock';
import Switch from 'dashboard/components-next/switch/Switch.vue';

// "Bloquear IA" of the contact: the AI never answers this person, in any
// inbox, and calls go to people. Any member who talks to the customer can turn
// it on and off; each change goes to the audit log.
const props = defineProps({
  contactId: {
    type: [Number, String],
    default: null,
  },
});

const { t, locale } = useI18n();
const { status, isAiBlocked, loadFailed } = useContactAiBlock(
  () => props.contactId
);

const isSaving = ref(false);
const isLocked = computed(() => isSaving.value || !status.value);

const formatDate = value => {
  if (!value) return '';
  const date = new Date(value);
  if (Number.isNaN(date.getTime())) return '';
  return new Intl.DateTimeFormat(
    String(locale.value || 'en').replace('_', '-'),
    { dateStyle: 'short' }
  ).format(date);
};

const details = computed(() => {
  if (!isAiBlocked.value) return '';
  const date = formatDate(status.value.created_at);
  const name = status.value.created_by?.name;
  return name
    ? t('CONTACT_AI_BLOCK.ON_BY', { name, date })
    : t('CONTACT_AI_BLOCK.ON', { date });
});

// Hidden behind an info button (tap or hover), so the panel stays short.
const showHelp = ref(false);
watch(
  () => props.contactId,
  () => {
    showHelp.value = false;
  }
);

const toggle = async value => {
  if (isLocked.value || value === isAiBlocked.value) return;
  isSaving.value = true;
  try {
    await setContactAiBlock(props.contactId, value);
    useAlert(
      value ? t('CONTACT_AI_BLOCK.BLOCKED') : t('CONTACT_AI_BLOCK.UNBLOCKED')
    );
  } catch (_) {
    useAlert(t('CONTACT_AI_BLOCK.ERROR'));
  } finally {
    isSaving.value = false;
  }
};
</script>

<template>
  <div
    class="flex flex-col gap-0.5 w-full px-3 py-2"
    :class="{ 'bg-n-iris-3': isAiBlocked }"
    data-testid="contact-ai-block"
  >
    <div class="flex items-center justify-between gap-3">
      <span
        class="flex items-start min-w-0 gap-2 text-sm font-medium"
        :class="isAiBlocked ? 'text-n-iris-11' : 'text-n-slate-12'"
        :title="t('CONTACT_AI_BLOCK.HELP')"
      >
        <span class="i-lucide-bot-off size-4 flex-shrink-0 mt-0.5" />
        <span class="min-w-0 break-words">
          {{ t('CONTACT_AI_BLOCK.LABEL') }}
          <button
            type="button"
            class="inline-flex items-center justify-center p-0 align-middle rounded-full size-5 text-n-slate-10 hover:text-n-slate-12"
            :aria-label="t('CONTACT_PANEL.MARK_HELP')"
            :aria-expanded="showHelp"
            data-testid="contact-ai-block-help-toggle"
            @click="showHelp = !showHelp"
          >
            <span class="i-lucide-info size-3.5 flex-shrink-0" />
          </button>
        </span>
      </span>
      <Switch
        class="flex-shrink-0"
        :model-value="isAiBlocked"
        :disabled="isLocked"
        :aria-label="t('CONTACT_AI_BLOCK.LABEL')"
        data-testid="contact-ai-block-switch"
        @update:model-value="toggle"
      />
    </div>
    <p
      v-if="showHelp"
      class="text-xs text-n-slate-11 mb-0"
      data-testid="contact-ai-block-help"
    >
      {{ t('CONTACT_AI_BLOCK.HELP') }}
    </p>
    <p
      v-if="loadFailed"
      class="text-xs text-n-ruby-11 mb-0"
      data-testid="contact-ai-block-error"
    >
      {{ t('CONTACT_AI_BLOCK.LOAD_ERROR') }}
    </p>
    <template v-else-if="isAiBlocked">
      <p
        v-if="details"
        class="text-xs text-n-iris-11 mb-0"
        data-testid="contact-ai-block-details"
      >
        {{ details }}
      </p>
      <p
        class="text-xs text-n-slate-11 mb-0"
        data-testid="contact-ai-block-keeps"
      >
        {{ t('CONTACT_AI_BLOCK.KEEPS') }}
      </p>
    </template>
  </div>
</template>
