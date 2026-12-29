<script setup>
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { useAccount } from 'dashboard/composables/useAccount';
import {
  DEFAULT_MESSAGE,
  DESCRIPTION_TOKEN,
  LABEL_MAX,
  MESSAGE_MAX,
  PAYMENT_METHODS,
  formToSettings,
  messageError,
  settingsToForm,
} from 'dashboard/helper/paymentRequestSettings';
import BaseSettingsHeader from '../components/BaseSettingsHeader.vue';
import SettingsLayout from '../SettingsLayout.vue';
import PaymentRequestCard from 'dashboard/components-next/message/PaymentRequestCard.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import NextButton from 'dashboard/components-next/button/Button.vue';
import Switch from 'dashboard/components-next/switch/Switch.vue';
import TextArea from 'dashboard/components-next/textarea/TextArea.vue';

// Configurações > Solicitação de pagamento: the texts of the message and the
// payment buttons of the account.
const { t } = useI18n();
const { currentAccount, updateAccount } = useAccount();

const SAMPLE_AMOUNT = 15000;

const form = ref(settingsToForm());
const saved = ref('');
const isSaving = ref(false);

const snapshot = () => JSON.stringify(formToSettings(form.value));

// Only what the server has for this page fills it again: another change of the
// account does not erase what is being typed.
watch(
  () => JSON.stringify(currentAccount.value?.settings?.payment_request || {}),
  () => {
    form.value = settingsToForm(currentAccount.value?.settings);
    saved.value = snapshot();
  },
  { immediate: true }
);

const error = computed(() => messageError(form.value.message));
const hasChanges = computed(() => snapshot() !== saved.value);
const canSave = computed(
  () => hasChanges.value && !error.value && !isSaving.value
);
const allOff = computed(() =>
  PAYMENT_METHODS.every(method => !form.value.methods[method].enabled)
);
const isDefaultMessage = computed(
  () => form.value.message.trim() === DEFAULT_MESSAGE
);

const methodName = method =>
  t(`PAYMENT_REQUEST.SETTINGS.METHOD_${method.toUpperCase()}`);
const cardLabels = {
  pix: 'COPY_PIX',
  boleto: 'COPY_BOLETO',
  link: 'OPEN_LINK',
};
const defaultLabel = method => t(`PAYMENT_REQUEST.CARD.${cardLabels[method]}`);

// The same card of the conversation, with made-up data.
const preview = computed(() => {
  const { message, methods } = form.value;
  return {
    amountCents: SAMPLE_AMOUNT,
    description: t('PAYMENT_REQUEST.SETTINGS.PREVIEW_DESCRIPTION'),
    messageTemplate: message.trim() || DEFAULT_MESSAGE,
    labels: Object.fromEntries(
      PAYMENT_METHODS.map(method => [method, methods[method].label.trim()])
    ),
    pixCode: methods.pix.enabled ? 'pix' : null,
    boletoLine: methods.boleto.enabled ? 'boleto' : null,
    paymentLink: methods.link.enabled ? 'https://example.com' : null,
    via: 'interactive',
  };
});

const save = async () => {
  if (!canSave.value) return;
  isSaving.value = true;
  try {
    await updateAccount(
      { payment_request: formToSettings(form.value) },
      { silent: true }
    );
    saved.value = snapshot();
    useAlert(t('PAYMENT_REQUEST.SETTINGS.SAVED'));
  } catch {
    useAlert(t('PAYMENT_REQUEST.SETTINGS.SAVE_ERROR'));
  } finally {
    isSaving.value = false;
  }
};

const sectionClass =
  'flex min-w-0 flex-col gap-4 rounded-xl p-4 outline outline-1 -outline-offset-1 outline-n-weak';
</script>

<template>
  <SettingsLayout>
    <template #header>
      <BaseSettingsHeader
        :title="t('PAYMENT_REQUEST.SETTINGS.TITLE')"
        :description="t('PAYMENT_REQUEST.SETTINGS.DESCRIPTION')"
      />
    </template>
    <template #body>
      <div class="flex max-w-3xl flex-col gap-6 pb-10">
        <section :class="sectionClass">
          <div class="flex flex-col gap-1">
            <h3 class="mb-0 text-heading-2 text-n-slate-12">
              {{ t('PAYMENT_REQUEST.SETTINGS.BUTTON_TITLE') }}
            </h3>
            <p class="mb-0 text-body-main text-n-slate-11">
              {{ t('PAYMENT_REQUEST.SETTINGS.BUTTON_HINT') }}
            </p>
          </div>
          <Input
            v-model="form.buttonLabel"
            :label="t('PAYMENT_REQUEST.SETTINGS.BUTTON_LABEL')"
            :placeholder="t('PAYMENT_REQUEST.BUTTON')"
            :maxlength="LABEL_MAX"
            data-testid="payment-button-label"
          />
        </section>

        <section :class="sectionClass">
          <div class="flex flex-col gap-1">
            <h3 class="mb-0 text-heading-2 text-n-slate-12">
              {{ t('PAYMENT_REQUEST.SETTINGS.METHODS_TITLE') }}
            </h3>
            <p class="mb-0 text-body-main text-n-slate-11">
              {{ t('PAYMENT_REQUEST.SETTINGS.METHODS_HINT') }}
            </p>
          </div>
          <div
            v-for="method in PAYMENT_METHODS"
            :key="method"
            class="flex min-w-0 flex-col gap-2"
          >
            <div class="flex items-center justify-between gap-3">
              <span class="min-w-0 break-words text-heading-3 text-n-slate-12">
                {{ methodName(method) }}
              </span>
              <Switch
                v-model="form.methods[method].enabled"
                :aria-label="methodName(method)"
                :data-testid="`payment-${method}-switch`"
              />
            </div>
            <Input
              v-if="form.methods[method].enabled"
              v-model="form.methods[method].label"
              :placeholder="defaultLabel(method)"
              :aria-label="
                t('PAYMENT_REQUEST.SETTINGS.METHOD_LABEL', {
                  method: methodName(method),
                })
              "
              :maxlength="LABEL_MAX"
              :data-testid="`payment-${method}-label`"
            />
          </div>
          <p
            v-if="allOff"
            class="mb-0 rounded-lg bg-n-amber-3 p-3 text-body-main text-n-amber-11"
            data-testid="payment-all-off"
          >
            {{ t('PAYMENT_REQUEST.SETTINGS.METHODS_ALL_OFF') }}
          </p>
          <p class="mb-0 text-body-main text-n-slate-11">
            {{ t('PAYMENT_REQUEST.SETTINGS.METHODS_WHATSAPP') }}
          </p>
        </section>

        <section :class="sectionClass">
          <div class="flex flex-col gap-1">
            <h3 class="mb-0 text-heading-2 text-n-slate-12">
              {{ t('PAYMENT_REQUEST.SETTINGS.MESSAGE_TITLE') }}
            </h3>
            <p class="mb-0 break-words text-body-main text-n-slate-11">
              {{
                t('PAYMENT_REQUEST.SETTINGS.MESSAGE_HINT', {
                  token: DESCRIPTION_TOKEN,
                })
              }}
            </p>
          </div>
          <TextArea
            id="payment-message"
            v-model="form.message"
            :label="t('PAYMENT_REQUEST.SETTINGS.MESSAGE_LABEL')"
            :placeholder="DEFAULT_MESSAGE"
            :max-length="MESSAGE_MAX"
            :message-type="error ? 'error' : 'info'"
            show-character-count
            auto-height
            min-height="6rem"
          />
          <p
            v-if="error"
            role="alert"
            class="mb-0 break-words text-body-main text-n-ruby-11"
            data-testid="payment-message-error"
          >
            {{
              t(`PAYMENT_REQUEST.SETTINGS.ERRORS.${error}`, {
                token: DESCRIPTION_TOKEN,
                max: MESSAGE_MAX,
              })
            }}
          </p>
          <div v-if="!isDefaultMessage">
            <NextButton
              :label="t('PAYMENT_REQUEST.SETTINGS.RESET_MESSAGE')"
              slate
              faded
              sm
              data-testid="payment-message-reset"
              @click="form.message = DEFAULT_MESSAGE"
            />
          </div>
        </section>

        <section :class="sectionClass">
          <h3 class="mb-0 text-heading-2 text-n-slate-12">
            {{ t('PAYMENT_REQUEST.SETTINGS.PREVIEW_TITLE') }}
          </h3>
          <div
            inert
            class="w-full max-w-80 rounded-xl bg-n-solid-blue px-4 py-3 text-n-slate-12"
            data-testid="payment-preview"
          >
            <PaymentRequestCard :request="preview" />
          </div>
        </section>

        <div>
          <NextButton
            :label="t('PAYMENT_REQUEST.SETTINGS.SAVE')"
            :disabled="!canSave"
            :is-loading="isSaving"
            data-testid="payment-settings-save"
            @click="save"
          />
        </div>
      </div>
    </template>
  </SettingsLayout>
</template>
