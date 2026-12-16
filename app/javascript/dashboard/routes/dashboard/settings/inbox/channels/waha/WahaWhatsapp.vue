<script setup>
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRouter } from 'vue-router';
import { useStore } from 'vuex';
import { useVuelidate } from '@vuelidate/core';
import { required } from '@vuelidate/validators';
import { isPhoneE164OrEmpty } from 'shared/helpers/Validators';
import Button from 'dashboard/components-next/button/Button.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import { useAlert } from 'dashboard/composables';
import WahaConnection from './WahaConnection.vue';

const { t } = useI18n();
const store = useStore();
const router = useRouter();

const inboxName = ref('');
const phoneNumber = ref('');
const createdInbox = ref(null);
const isConnected = ref(false);

const rules = {
  inboxName: { required },
  phoneNumber: { required, isPhoneE164OrEmpty },
};
const v$ = useVuelidate(rules, { inboxName, phoneNumber });

const uiFlags = computed(() => store.getters['inboxes/getUIFlags']);

const createChannel = async () => {
  v$.value.$touch();
  if (v$.value.$invalid) return;

  try {
    createdInbox.value = await store.dispatch('inboxes/createChannel', {
      name: inboxName.value.trim(),
      channel: {
        type: 'whatsapp',
        provider: 'waha',
        phone_number: phoneNumber.value.trim(),
      },
    });
  } catch (error) {
    useAlert(error.message || t('INBOX_MGMT.WAHA.CREATE_ERROR'));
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
      {{ t('INBOX_MGMT.WAHA.DESCRIPTION') }}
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
