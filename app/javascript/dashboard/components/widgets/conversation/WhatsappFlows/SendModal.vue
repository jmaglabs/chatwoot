<script setup>
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import WhatsappFlowsAPI from 'dashboard/api/whatsappFlows';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import TextArea from 'dashboard/components-next/textarea/TextArea.vue';
import Select from 'dashboard/components-next/select/Select.vue';
import NextButton from 'dashboard/components-next/button/Button.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import { FLOW_LIMITS, buildSendPayload, flowFormErrors } from './helpers';

// "Enviar Flow" of an official API (Cloud) conversation. Inside the 24-hour
// window it sends an interactive Flow message; outside it points to the
// templates that have a Flow button.
const props = defineProps({
  conversationId: {
    type: Number,
    required: true,
  },
});

const emit = defineEmits(['useTemplate']);

const { t } = useI18n();
const dialogRef = ref(null);
const isLoading = ref(false);
const isSending = ref(false);
const canReply = ref(true);
const flows = ref([]);

const emptyForm = () => ({
  whatsappFlowId: '',
  header: '',
  body: '',
  footer: '',
  cta: '',
  screen: '',
  data: [],
});
const form = ref(emptyForm());

const flowOptions = computed(() =>
  flows.value.map(flow => ({ value: flow.id, label: flow.name }))
);
const selectedFlow = computed(() =>
  flows.value.find(flow => flow.id === form.value.whatsappFlowId)
);
const screenOptions = computed(() =>
  (selectedFlow.value?.screens || []).map(screen => ({
    value: screen.id,
    label: screen.title ? `${screen.title} (${screen.id})` : screen.id,
  }))
);
const formErrors = computed(() => flowFormErrors(form.value));
// Only problems the agent must fix are shown; missing fields just keep Send off.
const errors = computed(() =>
  Object.entries(formErrors.value).reduce((shown, [field, code]) => {
    if (code === 'too_long') {
      shown[field] = t('WHATSAPP_FLOWS.SEND.TOO_LONG', {
        max: FLOW_LIMITS[field],
      });
    }
    if (code === 'invalid')
      shown[field] = t('WHATSAPP_FLOWS.SEND.DATA_INVALID');
    return shown;
  }, {})
);
const canSend = computed(
  () =>
    canReply.value &&
    !!selectedFlow.value &&
    !Object.keys(formErrors.value).length &&
    !isSending.value
);

const load = async () => {
  isLoading.value = true;
  try {
    const { data } = await WhatsappFlowsAPI.getForConversation(
      props.conversationId
    );
    canReply.value = data.can_reply !== false;
    flows.value = data.payload || [];
  } catch {
    flows.value = [];
    useAlert(t('WHATSAPP_FLOWS.SEND.LOAD_ERROR'));
  } finally {
    isLoading.value = false;
  }
};

const open = () => {
  form.value = emptyForm();
  dialogRef.value?.open();
  load();
};

const close = () => dialogRef.value?.close();

watch(
  () => form.value.whatsappFlowId,
  () => {
    form.value.screen = '';
  }
);

const addDataRow = () => form.value.data.push({ key: '', value: '' });
const removeDataRow = index => form.value.data.splice(index, 1);

const send = async () => {
  if (!canSend.value) return;
  isSending.value = true;
  try {
    await WhatsappFlowsAPI.send(
      props.conversationId,
      buildSendPayload(form.value)
    );
    useAlert(t('WHATSAPP_FLOWS.SEND.SUCCESS'));
    close();
  } catch (error) {
    const { status, data } = error?.response || {};
    const reason = data?.error || (status === 422 && data?.message);
    useAlert(reason || t('WHATSAPP_FLOWS.SEND.ERROR'));
  } finally {
    isSending.value = false;
  }
};

const useTemplate = () => {
  close();
  emit('useTemplate');
};

defineExpose({ open, close });
</script>

<template>
  <Dialog
    ref="dialogRef"
    :title="t('WHATSAPP_FLOWS.SEND.TITLE')"
    :description="t('WHATSAPP_FLOWS.SEND.DESCRIPTION')"
    :confirm-button-label="t('WHATSAPP_FLOWS.SEND.SEND')"
    :show-confirm-button="canReply && !!flows.length"
    :disable-confirm-button="!canSend"
    :is-loading="isSending"
    width="xl"
    overflow-y-auto
    @confirm="send"
  >
    <Spinner v-if="isLoading" />
    <div
      v-else-if="!canReply"
      class="flex flex-col gap-3 rounded-xl bg-n-amber-3 p-4"
      data-test-id="flow-outside-window"
    >
      <p class="text-sm font-medium text-n-amber-11">
        {{ t('WHATSAPP_FLOWS.SEND.OUTSIDE_WINDOW_TITLE') }}
      </p>
      <p class="text-sm text-n-amber-11">
        {{ t('WHATSAPP_FLOWS.SEND.OUTSIDE_WINDOW_BODY') }}
      </p>
      <div>
        <NextButton
          sm
          type="button"
          :label="t('WHATSAPP_FLOWS.SEND.USE_TEMPLATE')"
          data-test-id="flow-use-template"
          @click="useTemplate"
        />
      </div>
    </div>
    <p
      v-else-if="!flows.length"
      class="text-sm text-n-slate-11"
      data-test-id="flow-empty"
    >
      {{ t('WHATSAPP_FLOWS.SEND.NO_FLOWS') }}
    </p>
    <div v-else class="flex flex-col gap-4">
      <div class="flex flex-col gap-1">
        <label class="text-heading-3 text-n-slate-12">
          {{ t('WHATSAPP_FLOWS.SEND.FLOW') }}
        </label>
        <Select
          v-model="form.whatsappFlowId"
          class="!w-full [&>select]:w-full"
          :options="flowOptions"
          :placeholder="t('WHATSAPP_FLOWS.SEND.FLOW_PLACEHOLDER')"
          :aria-label="t('WHATSAPP_FLOWS.SEND.FLOW')"
          data-test-id="flow-select"
        />
      </div>
      <template v-if="selectedFlow">
        <div class="flex flex-col gap-1">
          <label class="text-heading-3 text-n-slate-12">
            {{ t('WHATSAPP_FLOWS.SEND.SCREEN') }}
          </label>
          <Select
            v-if="screenOptions.length"
            v-model="form.screen"
            class="!w-full [&>select]:w-full"
            :options="screenOptions"
            :placeholder="t('WHATSAPP_FLOWS.SEND.SCREEN_PLACEHOLDER')"
            :aria-label="t('WHATSAPP_FLOWS.SEND.SCREEN')"
          />
          <Input
            v-else
            v-model="form.screen"
            :placeholder="t('WHATSAPP_FLOWS.SEND.SCREEN_INPUT_PLACEHOLDER')"
          />
        </div>
        <Input
          v-model="form.header"
          :label="t('WHATSAPP_FLOWS.SEND.HEADER')"
          :maxlength="FLOW_LIMITS.header"
          :message="errors.header"
          :message-type="errors.header ? 'error' : 'info'"
        />
        <TextArea
          v-model="form.body"
          :label="t('WHATSAPP_FLOWS.SEND.BODY')"
          :placeholder="t('WHATSAPP_FLOWS.SEND.BODY_PLACEHOLDER')"
          :max-length="FLOW_LIMITS.body"
          show-character-count
          auto-height
          data-test-id="flow-body"
        />
        <Input
          v-model="form.footer"
          :label="t('WHATSAPP_FLOWS.SEND.FOOTER')"
          :maxlength="FLOW_LIMITS.footer"
          :message="errors.footer"
          :message-type="errors.footer ? 'error' : 'info'"
        />
        <Input
          v-model="form.cta"
          :label="t('WHATSAPP_FLOWS.SEND.CTA')"
          :placeholder="t('WHATSAPP_FLOWS.SEND.CTA_PLACEHOLDER')"
          :maxlength="FLOW_LIMITS.cta"
          :message="errors.cta || t('WHATSAPP_FLOWS.SEND.CTA_HINT')"
          :message-type="errors.cta ? 'error' : 'info'"
          data-test-id="flow-cta"
        />
        <div class="flex flex-col gap-2">
          <div class="flex flex-col">
            <span class="text-heading-3 text-n-slate-12">
              {{ t('WHATSAPP_FLOWS.SEND.DATA') }}
            </span>
            <span class="text-xs text-n-slate-11">
              {{ t('WHATSAPP_FLOWS.SEND.DATA_HINT') }}
            </span>
          </div>
          <div
            v-for="(row, index) in form.data"
            :key="index"
            class="flex items-start gap-2"
            data-test-id="flow-data-row"
          >
            <Input
              v-model="row.key"
              class="flex-1"
              :placeholder="t('WHATSAPP_FLOWS.SEND.DATA_KEY')"
            />
            <Input
              v-model="row.value"
              class="flex-1"
              :placeholder="t('WHATSAPP_FLOWS.SEND.DATA_VALUE')"
            />
            <NextButton
              ghost
              slate
              sm
              type="button"
              icon="i-lucide-trash-2"
              :aria-label="t('WHATSAPP_FLOWS.SEND.REMOVE_DATA')"
              @click="removeDataRow(index)"
            />
          </div>
          <p v-if="errors.data" class="text-xs text-n-ruby-11">
            {{ errors.data }}
          </p>
          <div>
            <NextButton
              faded
              slate
              sm
              type="button"
              icon="i-lucide-plus"
              :label="t('WHATSAPP_FLOWS.SEND.ADD_DATA')"
              data-test-id="flow-add-data"
              @click="addDataRow"
            />
          </div>
        </div>
      </template>
    </div>
  </Dialog>
</template>
