<script setup>
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import ConversationExportsAPI from 'dashboard/api/conversationExports';
import { fromLocalInput } from 'dashboard/routes/dashboard/crm/reminderHelpers';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import Input from 'dashboard/components-next/input/Input.vue';

// "Exportar conversa (PDF)": asks for the period and whether private notes go
// in, then queues the PDF. The agent is told when it is ready.
const props = defineProps({
  conversationId: {
    type: [String, Number],
    required: true,
  },
});

const emit = defineEmits(['created']);

const { t } = useI18n();

const dialogRef = ref(null);
const scope = ref('all');
const sinceLocal = ref('');
const untilLocal = ref('');
const includePrivate = ref(false);
const isSaving = ref(false);
const error = ref('');

const isPeriod = computed(() => scope.value === 'period');

const browserTimeZone = () => {
  try {
    return Intl.DateTimeFormat().resolvedOptions().timeZone || 'UTC';
  } catch {
    return 'UTC';
  }
};

function open() {
  scope.value = 'all';
  sinceLocal.value = '';
  untilLocal.value = '';
  includePrivate.value = false;
  error.value = '';
  dialogRef.value?.open();
}

function buildOptions() {
  const options = {
    include_private: includePrivate.value,
    time_zone: browserTimeZone(),
  };
  if (!isPeriod.value) return options;

  const since = fromLocalInput(sinceLocal.value);
  const until = fromLocalInput(untilLocal.value);
  if (!since && !until) {
    error.value = t('CONVERSATION_EXPORTS.EXPORT.PERIOD_REQUIRED');
    return null;
  }
  if (since && until && new Date(since) > new Date(until)) {
    error.value = t('CONVERSATION_EXPORTS.EXPORT.PERIOD_INVALID');
    return null;
  }
  if (since) options.since = since;
  if (until) options.until = until;
  return options;
}

async function submit() {
  if (isSaving.value) return;
  error.value = '';
  const options = buildOptions();
  if (!options) return;

  isSaving.value = true;
  try {
    const { data } = await ConversationExportsAPI.create(
      props.conversationId,
      options
    );
    dialogRef.value?.close();
    useAlert(t('CONVERSATION_EXPORTS.EXPORT.QUEUED'));
    emit('created', data);
  } catch (failure) {
    error.value =
      failure?.response?.data?.error ||
      failure?.response?.data?.message ||
      t('CONVERSATION_EXPORTS.EXPORT.ERROR');
  } finally {
    isSaving.value = false;
  }
}

defineExpose({ open });
</script>

<template>
  <Dialog
    ref="dialogRef"
    :title="t('CONVERSATION_EXPORTS.EXPORT.TITLE')"
    :description="t('CONVERSATION_EXPORTS.EXPORT.DESCRIPTION')"
    :confirm-button-label="t('CONVERSATION_EXPORTS.EXPORT.CONFIRM')"
    :cancel-button-label="t('CONVERSATION_EXPORTS.EXPORT.CANCEL')"
    :is-loading="isSaving"
    width="md"
    @confirm="submit"
  >
    <div class="flex flex-col gap-4">
      <fieldset class="flex flex-col gap-2 m-0 p-0 border-0">
        <legend class="mb-2 text-sm font-medium text-n-slate-12">
          {{ t('CONVERSATION_EXPORTS.EXPORT.WHAT') }}
        </legend>
        <label class="flex items-center gap-2 text-sm text-n-slate-12">
          <input v-model="scope" type="radio" value="all" name="scope" />
          {{ t('CONVERSATION_EXPORTS.EXPORT.WHOLE_CONVERSATION') }}
        </label>
        <label class="flex items-center gap-2 text-sm text-n-slate-12">
          <input v-model="scope" type="radio" value="period" name="scope" />
          {{ t('CONVERSATION_EXPORTS.EXPORT.PERIOD') }}
        </label>
      </fieldset>

      <div v-if="isPeriod" class="grid grid-cols-1 gap-3 sm:grid-cols-2">
        <Input
          v-model="sinceLocal"
          type="datetime-local"
          :label="t('CONVERSATION_EXPORTS.EXPORT.SINCE')"
        />
        <Input
          v-model="untilLocal"
          type="datetime-local"
          :label="t('CONVERSATION_EXPORTS.EXPORT.UNTIL')"
        />
      </div>

      <label class="flex items-start gap-2 text-sm text-n-slate-12">
        <input v-model="includePrivate" type="checkbox" class="mt-1" />
        <span class="flex flex-col gap-0.5">
          {{ t('CONVERSATION_EXPORTS.EXPORT.INCLUDE_PRIVATE') }}
          <span class="text-xs text-n-slate-11">
            {{ t('CONVERSATION_EXPORTS.EXPORT.INCLUDE_PRIVATE_HINT') }}
          </span>
        </span>
      </label>

      <p class="m-0 text-xs text-n-slate-11">
        {{ t('CONVERSATION_EXPORTS.EXPORT.AUDIT_NOTICE') }}
      </p>

      <p v-if="error" role="alert" class="m-0 text-sm text-n-ruby-11">
        {{ error }}
      </p>
    </div>
  </Dialog>
</template>
