<script>
import { useVuelidate } from '@vuelidate/core';
import { required, requiredIf, url, minLength } from '@vuelidate/validators';
import wootConstants from 'dashboard/constants/globals';
import { getI18nKey } from 'dashboard/routes/dashboard/settings/helper/settingsHelper';
import { copyTextToClipboard } from 'shared/helpers/clipboard';
import { useAlert } from 'dashboard/composables';
import { useConfig } from 'dashboard/composables/useConfig';
import NextButton from 'dashboard/components-next/button/Button.vue';

const { EXAMPLE_WEBHOOK_URL } = wootConstants;

const SUPPORTED_WEBHOOK_EVENTS = [
  'conversation_created',
  'conversation_status_changed',
  'conversation_updated',
  'message_created',
  'message_updated',
  'webwidget_triggered',
  'contact_created',
  'contact_updated',
  'conversation_typing_on',
  'conversation_typing_off',
  'article_created',
  'article_updated',
  'article_deleted',
  'crm_task_created',
  'crm_task_stage_changed',
];

// Same minimum as the Webhook model.
const SIGNING_SECRET_MIN_LENGTH = 16;

export default {
  components: {
    NextButton,
  },
  props: {
    value: {
      type: Object,
      default: () => ({}),
    },
    isSubmitting: {
      type: Boolean,
      default: false,
    },
    submitLabel: {
      type: String,
      required: true,
    },
  },
  emits: ['submit', 'cancel'],
  setup() {
    return { v$: useVuelidate() };
  },
  validations() {
    return {
      url: {
        required,
        minLength: minLength(7),
        url,
      },
      subscriptions: {
        required,
      },
      signingSecret: {
        required: requiredIf(() => this.needsSigningSecret),
        minLength: minLength(SIGNING_SECRET_MIN_LENGTH),
      },
    };
  },
  data() {
    const { inboxEventsEnabled } = useConfig();
    return {
      url: this.value.url || '',
      name: this.value.name || '',
      subscriptions: this.value.subscriptions || [],
      payloadFormat: this.value.payload_format || 'chatwoot',
      signingSecret: '',
      secretVisible: false,
      supportedWebhookEvents: inboxEventsEnabled
        ? [...SUPPORTED_WEBHOOK_EVENTS, 'inbox_updated']
        : SUPPORTED_WEBHOOK_EVENTS,
    };
  },
  computed: {
    isOpenbotFormat() {
      return this.payloadFormat === 'openbot';
    },
    hasSecret() {
      return !!this.value.secret && !this.isOpenbotFormat;
    },
    // OpenBot only knows the secret created in the routine, so it must be pasted when the format is chosen.
    needsSigningSecret() {
      return this.isOpenbotFormat && this.value.payload_format !== 'openbot';
    },
    payloadFormatOptions() {
      return [
        {
          value: 'chatwoot',
          label: this.$t(
            'INTEGRATION_SETTINGS.WEBHOOK.FORM.PAYLOAD_FORMAT.CHATWOOT'
          ),
        },
        {
          value: 'openbot',
          label: this.$t(
            'INTEGRATION_SETTINGS.WEBHOOK.FORM.PAYLOAD_FORMAT.OPENBOT'
          ),
        },
      ];
    },
    signingSecretPlaceholder() {
      return this.needsSigningSecret
        ? this.$t(
            'INTEGRATION_SETTINGS.WEBHOOK.FORM.SIGNING_SECRET.PLACEHOLDER'
          )
        : this.$t(
            'INTEGRATION_SETTINGS.WEBHOOK.FORM.SIGNING_SECRET.KEEP_PLACEHOLDER'
          );
    },
    webhookURLInputPlaceholder() {
      return this.$t(
        'INTEGRATION_SETTINGS.WEBHOOK.FORM.END_POINT.PLACEHOLDER',
        {
          webhookExampleURL: EXAMPLE_WEBHOOK_URL,
        }
      );
    },
    webhookNameInputPlaceholder() {
      return this.$t('INTEGRATION_SETTINGS.WEBHOOK.FORM.NAME.PLACEHOLDER');
    },
  },
  methods: {
    onSubmit() {
      const webhook = {
        url: this.url,
        name: this.name,
        subscriptions: this.subscriptions,
        payload_format: this.payloadFormat,
      };
      // A blank field keeps the saved secret.
      const signingSecret = this.signingSecret.trim();
      if (this.isOpenbotFormat && signingSecret) {
        webhook.signing_secret = signingSecret;
      }
      this.$emit('submit', webhook);
    },
    async copySecret() {
      await copyTextToClipboard(this.value.secret);
      useAlert(this.$t('INTEGRATION_SETTINGS.WEBHOOK.SECRET.COPY_SUCCESS'));
    },
    getI18nKey,
  },
};
</script>

<template>
  <form class="flex flex-col w-full" @submit.prevent="onSubmit">
    <div class="w-full">
      <label :class="{ error: v$.url.$error }">
        {{ $t('INTEGRATION_SETTINGS.WEBHOOK.FORM.END_POINT.LABEL') }}
        <input
          v-model="url"
          type="text"
          name="url"
          :placeholder="webhookURLInputPlaceholder"
          @input="v$.url.$touch"
        />
        <span v-if="v$.url.$error" class="message">
          {{ $t('INTEGRATION_SETTINGS.WEBHOOK.FORM.END_POINT.ERROR') }}
        </span>
      </label>
      <label>
        {{ $t('INTEGRATION_SETTINGS.WEBHOOK.FORM.NAME.LABEL') }}
        <input
          v-model="name"
          type="text"
          name="name"
          :placeholder="webhookNameInputPlaceholder"
        />
      </label>
      <label>
        {{ $t('INTEGRATION_SETTINGS.WEBHOOK.FORM.PAYLOAD_FORMAT.LABEL') }}
        <select v-model="payloadFormat" name="payload_format" class="!mb-1">
          <option
            v-for="option in payloadFormatOptions"
            :key="option.value"
            :value="option.value"
          >
            {{ option.label }}
          </option>
        </select>
        <p class="mt-0 mb-4 text-xs text-n-slate-11">
          {{ $t('INTEGRATION_SETTINGS.WEBHOOK.FORM.PAYLOAD_FORMAT.HELP') }}
        </p>
      </label>
      <label v-if="isOpenbotFormat" :class="{ error: v$.signingSecret.$error }">
        {{ $t('INTEGRATION_SETTINGS.WEBHOOK.FORM.SIGNING_SECRET.LABEL') }}
        <input
          v-model="signingSecret"
          type="password"
          name="signing_secret"
          autocomplete="new-password"
          :placeholder="signingSecretPlaceholder"
          @input="v$.signingSecret.$touch"
        />
        <span v-if="v$.signingSecret.$error" class="message">
          {{ $t('INTEGRATION_SETTINGS.WEBHOOK.FORM.SIGNING_SECRET.ERROR') }}
        </span>
      </label>
      <label v-if="hasSecret" class="mb-4">
        {{ $t('INTEGRATION_SETTINGS.WEBHOOK.SECRET.LABEL') }}
        <div class="flex items-center gap-2">
          <input
            :value="
              secretVisible ? value.secret : '••••••••••••••••••••••••••••••••'
            "
            type="text"
            readonly
            class="!mb-0 font-mono"
          />
          <NextButton
            v-tooltip.top="$t('INTEGRATION_SETTINGS.WEBHOOK.SECRET.TOGGLE')"
            type="button"
            :icon="secretVisible ? 'i-lucide-eye-off' : 'i-lucide-eye'"
            slate
            faded
            @click="secretVisible = !secretVisible"
          />
          <NextButton
            v-tooltip.top="$t('INTEGRATION_SETTINGS.WEBHOOK.SECRET.COPY')"
            type="button"
            icon="i-lucide-copy"
            slate
            faded
            @click="copySecret"
          />
        </div>
      </label>
      <label :class="{ error: v$.url.$error }" class="mb-2">
        {{ $t('INTEGRATION_SETTINGS.WEBHOOK.FORM.SUBSCRIPTIONS.LABEL') }}
      </label>
      <div class="flex flex-col gap-2.5 mb-4">
        <div
          v-for="event in supportedWebhookEvents"
          :key="event"
          class="flex items-center"
        >
          <input
            :id="event"
            v-model="subscriptions"
            type="checkbox"
            :value="event"
            name="subscriptions"
            class="mr-2"
          />
          <label :for="event" class="text-sm">
            {{
              `${$t(
                getI18nKey(
                  'INTEGRATION_SETTINGS.WEBHOOK.FORM.SUBSCRIPTIONS.EVENTS',
                  event
                )
              )} (${event})`
            }}
          </label>
        </div>
      </div>
    </div>

    <div class="flex flex-row justify-end w-full gap-2 px-0 py-2">
      <NextButton
        faded
        slate
        type="reset"
        :label="$t('INTEGRATION_SETTINGS.WEBHOOK.FORM.CANCEL')"
        @click.prevent="$emit('cancel')"
      />
      <NextButton
        type="submit"
        :disabled="v$.$invalid || isSubmitting"
        :is-loading="isSubmitting"
        :label="submitLabel"
      />
    </div>
  </form>
</template>
