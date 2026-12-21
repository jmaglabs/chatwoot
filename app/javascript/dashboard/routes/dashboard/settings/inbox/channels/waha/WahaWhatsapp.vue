<script setup>
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRouter } from 'vue-router';
import { useStore } from 'vuex';
import { useVuelidate } from '@vuelidate/core';
import { required, requiredIf } from '@vuelidate/validators';
import { isPhoneE164OrEmpty } from 'shared/helpers/Validators';
import { WHATSAPP_WEB_PROVIDER_NAMES } from 'shared/constants/whatsappWeb';
import Button from 'dashboard/components-next/button/Button.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import { useAlert } from 'dashboard/composables';
import WahaConnection from './WahaConnection.vue';

// WhatsApp by QR code: WAHA, Evolution API, Uazapi or Z-API. Z-API instances are created on the
// Z-API panel, so its form also takes the instance ID and token.
const props = defineProps({
  provider: { type: String, default: 'waha' },
});

const { t } = useI18n();
const store = useStore();
const router = useRouter();

const QR_DESCRIPTIONS = {
  evolution: 'EVOLUTION',
  uazapi: 'UAZAPI',
  zapi: 'ZAPI',
};
// Same rule as the server: letters, digits, "-" and "_".
const INSTANCE_VALUE = /^[A-Za-z0-9_-]{8,64}$/;
const instanceValue = value => !value || INSTANCE_VALUE.test(value.trim());

const isZapi = computed(() => props.provider === 'zapi');
const providerName = computed(
  () => WHATSAPP_WEB_PROVIDER_NAMES[props.provider] || ''
);
const description = computed(() =>
  QR_DESCRIPTIONS[props.provider]
    ? t(`INBOX_MGMT.WHATSAPP_QR.DESCRIPTION.${QR_DESCRIPTIONS[props.provider]}`)
    : t('INBOX_MGMT.WAHA.DESCRIPTION')
);

const inboxName = ref('');
const phoneNumber = ref('');
const instanceId = ref('');
const instanceToken = ref('');
const createdInbox = ref(null);
const isConnected = ref(false);

const rules = {
  inboxName: { required },
  phoneNumber: { required, isPhoneE164OrEmpty },
  instanceId: { required: requiredIf(isZapi), instanceValue },
  instanceToken: { required: requiredIf(isZapi), instanceValue },
};
const v$ = useVuelidate(rules, {
  inboxName,
  phoneNumber,
  instanceId,
  instanceToken,
});

const uiFlags = computed(() => store.getters['inboxes/getUIFlags']);

const createError = () =>
  props.provider === 'waha'
    ? t('INBOX_MGMT.WAHA.CREATE_ERROR')
    : t('INBOX_MGMT.WHATSAPP_QR.CREATE_ERROR', {
        provider: providerName.value,
      });

const createChannel = async () => {
  v$.value.$touch();
  if (v$.value.$invalid) return;

  const channel = {
    type: 'whatsapp',
    provider: props.provider,
    phone_number: phoneNumber.value.trim(),
  };
  if (isZapi.value) {
    channel.provider_config = {
      instance_id: instanceId.value.trim(),
      instance_token: instanceToken.value.trim(),
    };
  }

  try {
    createdInbox.value = await store.dispatch('inboxes/createChannel', {
      name: inboxName.value.trim(),
      channel,
    });
    instanceToken.value = '';
  } catch (error) {
    useAlert(error.message || createError());
  }
};

const goToAgents = () => {
  router.replace({
    name: 'settings_inboxes_add_agents',
    params: { page: 'new', inbox_id: createdInbox.value.id },
  });
};
</script>

<template>
  <div v-if="createdInbox" class="flex flex-col gap-6">
    <div>
      <h2 class="mb-1 text-base font-medium text-n-slate-12">
        {{ t('INBOX_MGMT.WAHA.CONNECT_TITLE') }}
      </h2>
      <p class="text-sm text-n-slate-11">
        {{ t('INBOX_MGMT.WAHA.CONNECT_DESCRIPTION') }}
      </p>
    </div>
    <WahaConnection
      :inbox-id="createdInbox.id"
      :phone-number="phoneNumber"
      auto-start
      @connected="isConnected = true"
    />
    <div class="flex gap-2 border-t border-n-weak pt-5">
      <Button
        :label="
          isConnected
            ? t('INBOX_MGMT.WAHA.CONTINUE')
            : t('INBOX_MGMT.WAHA.CONTINUE_LATER')
        "
        :variant="isConnected ? 'solid' : 'faded'"
        data-test-id="waha-continue"
        @click="goToAgents"
      />
    </div>
  </div>

  <form v-else class="flex flex-col gap-4" @submit.prevent="createChannel">
    <p class="text-sm text-n-slate-11">
      {{ description }}
    </p>
    <Input
      v-model="inboxName"
      :label="t('INBOX_MGMT.ADD.WHATSAPP.INBOX_NAME.LABEL')"
      :placeholder="t('INBOX_MGMT.ADD.WHATSAPP.INBOX_NAME.PLACEHOLDER')"
      :message="
        v$.inboxName.$error ? t('INBOX_MGMT.ADD.WHATSAPP.INBOX_NAME.ERROR') : ''
      "
      :message-type="v$.inboxName.$error ? 'error' : 'info'"
      @blur="v$.inboxName.$touch"
    />
    <Input
      v-model="phoneNumber"
      :label="t('INBOX_MGMT.ADD.WHATSAPP.PHONE_NUMBER.LABEL')"
      :placeholder="t('INBOX_MGMT.ADD.WHATSAPP.PHONE_NUMBER.PLACEHOLDER')"
      :message="
        v$.phoneNumber.$error
          ? t('INBOX_MGMT.ADD.WHATSAPP.PHONE_NUMBER.ERROR')
          : t('INBOX_MGMT.WAHA.PHONE_HINT')
      "
      :message-type="v$.phoneNumber.$error ? 'error' : 'info'"
      @blur="v$.phoneNumber.$touch"
    />
    <template v-if="isZapi">
      <Input
        v-model="instanceId"
        :label="t('INBOX_MGMT.WHATSAPP_QR.INSTANCE_ID.LABEL')"
        :placeholder="t('INBOX_MGMT.WHATSAPP_QR.INSTANCE_ID.PLACEHOLDER')"
        :message="
          v$.instanceId.$error
            ? t('INBOX_MGMT.WHATSAPP_QR.INSTANCE_ID.ERROR')
            : ''
        "
        :message-type="v$.instanceId.$error ? 'error' : 'info'"
        autocomplete="off"
        spellcheck="false"
        data-test-id="whatsapp-qr-instance-id"
        @blur="v$.instanceId.$touch"
      />
      <Input
        v-model="instanceToken"
        type="password"
        :label="t('INBOX_MGMT.WHATSAPP_QR.INSTANCE_TOKEN.LABEL')"
        :placeholder="t('INBOX_MGMT.WHATSAPP_QR.INSTANCE_TOKEN.PLACEHOLDER')"
        :message="
          v$.instanceToken.$error
            ? t('INBOX_MGMT.WHATSAPP_QR.INSTANCE_TOKEN.ERROR')
            : t('INBOX_MGMT.WHATSAPP_QR.INSTANCE_TOKEN.HINT')
        "
        :message-type="v$.instanceToken.$error ? 'error' : 'info'"
        autocomplete="new-password"
        data-test-id="whatsapp-qr-instance-token"
        @blur="v$.instanceToken.$touch"
      />
    </template>
    <div>
      <Button
        type="submit"
        :label="t('INBOX_MGMT.WAHA.CREATE_BUTTON')"
        :is-loading="uiFlags.isCreating"
        data-test-id="waha-create"
      />
    </div>
  </form>
</template>
