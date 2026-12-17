<script setup>
import { computed, reactive, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import PaymentRequestsAPI from 'dashboard/api/paymentRequests';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import {
  DESCRIPTION_MAX,
  buildPaymentPayload,
  parsePixCode,
  paymentFormErrors,
  todayInBrasilia,
} from './helpers';

// "Solicitar pagamento" of a conversation. Phase 1 has only the "Manual" tab:
// the agent types the amount and pastes PIX, boleto or link made elsewhere.
// "Cobrança existente" needs a billing system and stays disabled ("em breve").
const props = defineProps({
  conversationId: {
    type: Number,
    required: true,
  },
});

const { t } = useI18n();
const dialogRef = ref(null);
const isLoading = ref(false);
const isSending = ref(false);
const attempted = ref(false);
const status = ref({ can_reply: true, delivery: 'text', blocked_reason: null });

const emptyForm = () => ({
  amount: '',
  description: '',
  dueDate: '',
  pixCode: '',
  pixKey: '',
  boletoLine: '',
  paymentLink: '',
});
const form = reactive(emptyForm());
const touched = reactive({});

const isCloud = computed(() => status.value.delivery === 'whatsapp_cloud');
const today = computed(() => todayInBrasilia());
const pixFromCode = computed(() =>
  form.pixCode ? parsePixCode(form.pixCode) : null
);
const showPixKey = computed(
  () => isCloud.value && !!pixFromCode.value?.valid && !pixFromCode.value.key
);
const fieldErrors = computed(() =>
  paymentFormErrors(form, { isCloud: isCloud.value, today: today.value })
);
const blockedMessage = computed(() => {
  if (!status.value.can_reply) return null;
  if (status.value.blocked_reason === 'account_paused')
    return t('PAYMENT_REQUEST.MODAL.BLOCKED_ACCOUNT_PAUSED');
  if (status.value.blocked_reason === 'outside_hours')
    return t('PAYMENT_REQUEST.MODAL.BLOCKED_OUTSIDE_HOURS');
  return null;
});
const canSend = computed(
  () =>
    !isLoading.value &&
    !isSending.value &&
    status.value.can_reply &&
    !blockedMessage.value
);

const errorFor = field => {
  const code = fieldErrors.value[field];
  if (!code || !(attempted.value || touched[field])) return '';
  return t(`PAYMENT_REQUEST.ERRORS.${code}`, { max: DESCRIPTION_MAX });
};

const touch = field => {
  touched[field] = true;
};

const load = async () => {
  isLoading.value = true;
  try {
    const { data } = await PaymentRequestsAPI.getStatus(props.conversationId);
    status.value = {
      can_reply: data.can_reply !== false,
      delivery: data.delivery || 'text',
      blocked_reason: data.blocked_reason || null,
    };
  } catch {
    useAlert(t('PAYMENT_REQUEST.MODAL.LOAD_ERROR'));
  } finally {
    isLoading.value = false;
  }
};

const open = () => {
  Object.assign(form, emptyForm());
  Object.keys(touched).forEach(key => delete touched[key]);
  attempted.value = false;
  dialogRef.value?.open();
  load();
};

const close = () => dialogRef.value?.close();

const send = async () => {
  if (!canSend.value) return;
  attempted.value = true;
  if (Object.keys(fieldErrors.value).length) return;
  isSending.value = true;
  try {
    await PaymentRequestsAPI.send(
      props.conversationId,
      buildPaymentPayload({
        ...form,
        pixKey: showPixKey.value ? form.pixKey : '',
      })
    );
    useAlert(t('PAYMENT_REQUEST.MODAL.SUCCESS'));
    close();
  } catch (error) {
    useAlert(error?.response?.data?.error || t('PAYMENT_REQUEST.MODAL.ERROR'));
  } finally {
    isSending.value = false;
  }
};

const labelClass = 'text-heading-3 text-n-slate-12';
const optionalClass = 'text-xs font-normal text-n-slate-11';
const errorClass = 'mb-0 text-label-small text-n-ruby-9 break-words';
const fieldClass =
  'block w-full reset-base text-sm !mb-0 px-3 py-2 rounded-lg bg-n-alpha-black2 text-n-slate-12 outline outline-1 outline-offset-[-1px] border-none placeholder:text-n-slate-10';
const outlineFor = field =>
  errorFor(field)
    ? 'outline-n-ruby-8'
    : 'outline-n-weak focus:outline-n-brand hover:outline-n-slate-6';

defineExpose({ open, close });
</script>

<template>
  <Dialog
    ref="dialogRef"
    :title="t('PAYMENT_REQUEST.MODAL.TITLE')"
    :confirm-button-label="t('PAYMENT_REQUEST.MODAL.SEND')"
    :cancel-button-label="t('PAYMENT_REQUEST.MODAL.CANCEL')"
    :show-confirm-button="status.can_reply"
    :disable-confirm-button="!canSend"
    :is-loading="isSending"
    width="lg"
    overflow-y-auto
    @confirm="send"
  >
    <div class="flex flex-col gap-4 min-w-0" data-test-id="payment-request">
      <div
        class="grid grid-cols-2 gap-1 p-1 rounded-lg bg-n-alpha-black2"
        role="tablist"
      >
        <button
          type="button"
          role="tab"
          aria-selected="false"
          disabled
          :title="t('PAYMENT_REQUEST.MODAL.EXISTING_SOON')"
          class="flex flex-wrap items-center justify-center gap-1 px-2 py-1.5 text-sm rounded-md text-n-slate-10 cursor-not-allowed"
          data-test-id="payment-tab-existing"
        >
          <span class="i-lucide-file-text size-4 shrink-0" />
          <span>{{ t('PAYMENT_REQUEST.MODAL.TAB_EXISTING') }}</span>
          <span
            class="px-1.5 rounded-full text-xxs font-medium bg-n-slate-3 text-n-slate-11"
          >
            {{ t('PAYMENT_REQUEST.MODAL.SOON') }}
          </span>
        </button>
        <button
          type="button"
          role="tab"
          aria-selected="true"
          class="flex items-center justify-center gap-1 px-2 py-1.5 text-sm font-medium rounded-md bg-n-solid-1 text-n-slate-12 shadow-sm"
          data-test-id="payment-tab-manual"
        >
          <span class="i-lucide-pencil size-4 shrink-0" />
          <span>{{ t('PAYMENT_REQUEST.MODAL.TAB_MANUAL') }}</span>
        </button>
      </div>

      <Spinner v-if="isLoading" class="mx-auto" />
      <div
        v-else-if="!status.can_reply"
        class="flex flex-col gap-2 p-4 rounded-xl bg-n-amber-3"
        data-test-id="payment-outside-window"
      >
        <p class="mb-0 text-sm font-medium text-n-amber-11">
          {{ t('PAYMENT_REQUEST.MODAL.OUTSIDE_WINDOW_TITLE') }}
        </p>
        <p class="mb-0 text-sm text-n-amber-11">
          {{ t('PAYMENT_REQUEST.MODAL.OUTSIDE_WINDOW_BODY') }}
        </p>
      </div>
      <template v-else>
        <p
          v-if="blockedMessage"
          class="p-3 mb-0 text-sm rounded-lg bg-n-amber-3 text-n-amber-11"
          data-test-id="payment-blocked"
        >
          {{ blockedMessage }}
        </p>
        <p class="mb-0 text-xs text-n-slate-11">
          {{ t('PAYMENT_REQUEST.MODAL.MANUAL_HINT') }}
        </p>

        <div class="flex flex-col gap-1">
          <label :class="labelClass" for="payment-amount">
            {{ t('PAYMENT_REQUEST.MODAL.AMOUNT') }}
            <span class="text-n-ruby-9">*</span>
          </label>
          <div
            class="flex items-stretch rounded-lg bg-n-alpha-black2 outline outline-1 outline-offset-[-1px]"
            :class="outlineFor('amount')"
          >
            <span
              class="flex items-center px-3 text-sm border-r text-n-slate-11 border-n-weak"
            >
              {{ 'R$' }}
            </span>
            <input
              id="payment-amount"
              v-model="form.amount"
              type="text"
              inputmode="decimal"
              autocomplete="off"
              class="flex-1 min-w-0 px-3 py-2 !mb-0 text-sm bg-transparent border-none reset-base text-n-slate-12 placeholder:text-n-slate-10 focus:outline-none"
              :placeholder="t('PAYMENT_REQUEST.MODAL.AMOUNT_PLACEHOLDER')"
              data-test-id="payment-amount"
              @blur="touch('amount')"
            />
          </div>
          <p v-if="errorFor('amount')" :class="errorClass">
            {{ errorFor('amount') }}
          </p>
        </div>

        <div class="flex flex-col gap-1">
          <label :class="labelClass" for="payment-description">
            {{ t('PAYMENT_REQUEST.MODAL.DESCRIPTION') }}
            <span class="text-n-ruby-9">*</span>
            <span :class="optionalClass">
              ({{ t('PAYMENT_REQUEST.MODAL.DESCRIPTION_HINT') }})
            </span>
          </label>
          <input
            id="payment-description"
            v-model="form.description"
            type="text"
            :maxlength="DESCRIPTION_MAX"
            :class="[fieldClass, outlineFor('description')]"
            :placeholder="t('PAYMENT_REQUEST.MODAL.DESCRIPTION_PLACEHOLDER')"
            data-test-id="payment-description"
            @blur="touch('description')"
          />
          <p v-if="errorFor('description')" :class="errorClass">
            {{ errorFor('description') }}
          </p>
        </div>

        <div class="flex flex-col gap-1">
          <label :class="labelClass" for="payment-due-date">
            {{ t('PAYMENT_REQUEST.MODAL.DUE_DATE') }}
            <span :class="optionalClass">
              ({{ t('PAYMENT_REQUEST.MODAL.OPTIONAL') }})
            </span>
          </label>
          <input
            id="payment-due-date"
            v-model="form.dueDate"
            type="date"
            :min="today"
            :class="[fieldClass, outlineFor('dueDate')]"
            data-test-id="payment-due-date"
            @blur="touch('dueDate')"
          />
          <p v-if="errorFor('dueDate')" :class="errorClass">
            {{ errorFor('dueDate') }}
          </p>
        </div>

        <div class="flex flex-col gap-1">
          <label :class="labelClass" for="payment-pix">
            {{ t('PAYMENT_REQUEST.MODAL.PIX_CODE') }}
            <span :class="optionalClass">
              ({{ t('PAYMENT_REQUEST.MODAL.OPTIONAL') }})
            </span>
          </label>
          <textarea
            id="payment-pix"
            v-model="form.pixCode"
            rows="3"
            spellcheck="false"
            class="font-mono [overflow-wrap:anywhere]"
            :class="[fieldClass, outlineFor('pixCode')]"
            :placeholder="t('PAYMENT_REQUEST.MODAL.PIX_CODE_PLACEHOLDER')"
            data-test-id="payment-pix"
            @blur="touch('pixCode')"
          />
          <p v-if="errorFor('pixCode')" :class="errorClass">
            {{ errorFor('pixCode') }}
          </p>
          <p
            v-else-if="isCloud && pixFromCode?.key"
            class="mb-0 text-xs [overflow-wrap:anywhere] text-n-slate-11"
          >
            {{
              t('PAYMENT_REQUEST.MODAL.PIX_KEY_FOUND', { key: pixFromCode.key })
            }}
          </p>
        </div>

        <div v-if="showPixKey" class="flex flex-col gap-1">
          <label :class="labelClass" for="payment-pix-key">
            {{ t('PAYMENT_REQUEST.MODAL.PIX_KEY') }}
            <span class="text-n-ruby-9">*</span>
          </label>
          <input
            id="payment-pix-key"
            v-model="form.pixKey"
            type="text"
            autocomplete="off"
            :class="[fieldClass, outlineFor('pixKey')]"
            data-test-id="payment-pix-key"
            @blur="touch('pixKey')"
          />
          <p v-if="errorFor('pixKey')" :class="errorClass">
            {{ errorFor('pixKey') }}
          </p>
          <p v-else class="mb-0 text-xs text-n-slate-11">
            {{ t('PAYMENT_REQUEST.MODAL.PIX_KEY_HINT') }}
          </p>
        </div>

        <div class="flex flex-col gap-1">
          <label :class="labelClass" for="payment-boleto">
            {{ t('PAYMENT_REQUEST.MODAL.BOLETO') }}
            <span :class="optionalClass">
              ({{ t('PAYMENT_REQUEST.MODAL.OPTIONAL') }})
            </span>
          </label>
          <input
            id="payment-boleto"
            v-model="form.boletoLine"
            type="text"
            inputmode="numeric"
            autocomplete="off"
            :class="[fieldClass, outlineFor('boletoLine')]"
            :placeholder="t('PAYMENT_REQUEST.MODAL.BOLETO_PLACEHOLDER')"
            data-test-id="payment-boleto"
            @blur="touch('boletoLine')"
          />
          <p v-if="errorFor('boletoLine')" :class="errorClass">
            {{ errorFor('boletoLine') }}
          </p>
        </div>

        <div class="flex flex-col gap-1">
          <label :class="labelClass" for="payment-link">
            {{ t('PAYMENT_REQUEST.MODAL.LINK') }}
            <span :class="optionalClass">
              ({{ t('PAYMENT_REQUEST.MODAL.OPTIONAL') }})
            </span>
          </label>
          <input
            id="payment-link"
            v-model="form.paymentLink"
            type="url"
            inputmode="url"
            autocomplete="off"
            :class="[fieldClass, outlineFor('paymentLink')]"
            :placeholder="t('PAYMENT_REQUEST.MODAL.LINK_PLACEHOLDER')"
            data-test-id="payment-link"
            @blur="touch('paymentLink')"
          />
          <p v-if="errorFor('paymentLink')" :class="errorClass">
            {{ errorFor('paymentLink') }}
          </p>
        </div>

        <p
          v-if="errorFor('methods')"
          :class="errorClass"
          data-test-id="payment-methods-error"
        >
          {{ errorFor('methods') }}
        </p>
        <p class="mb-0 text-xs text-n-slate-11">
          {{ t('PAYMENT_REQUEST.MODAL.FOOTER_HINT') }}
          {{
            isCloud
              ? t('PAYMENT_REQUEST.MODAL.DELIVERY_CLOUD')
              : t('PAYMENT_REQUEST.MODAL.DELIVERY_TEXT')
          }}
        </p>
      </template>
    </div>
  </Dialog>
</template>
