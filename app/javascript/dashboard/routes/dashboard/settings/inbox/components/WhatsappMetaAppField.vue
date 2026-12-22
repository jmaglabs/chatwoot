<script setup>
import { computed, onMounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import InboxHealthAPI from 'dashboard/api/inboxHealth';
import NextButton from 'dashboard/components-next/button/Button.vue';

// Conexão e segurança › ID do app da Meta (manual WhatsApp Cloud inboxes).
// Filled from the inbox token until the administrator saves one. v-model is
// the App ID typed here, also used to check the app secret before it is saved.
const props = defineProps({
  inboxId: {
    type: Number,
    required: true,
  },
});

const appId = defineModel({ type: String, default: '' });

const PREFIX = 'INBOX_MGMT.SETTINGS_POPUP';
const APP_ID_FORMAT = /^\d{1,25}$/;

const { t } = useI18n();

const app = ref(null);
const loadError = ref(false);
const isSaving = ref(false);
const secretMatches = ref(null);

const apply = data => {
  app.value = data;
  appId.value = data.app_id || appId.value || '';
};

const load = async () => {
  try {
    const { data } = await InboxHealthAPI.getMetaApp(props.inboxId);
    apply(data);
    loadError.value = false;
  } catch {
    loadError.value = true;
  }
};

onMounted(load);

const trimmedAppId = computed(() => (appId.value || '').trim());
const isValid = computed(() => APP_ID_FORMAT.test(trimmedAppId.value));
const isChanged = computed(
  () => trimmedAppId.value !== (app.value?.app_id || '')
);
const canSave = computed(
  () =>
    isValid.value &&
    !isSaving.value &&
    (isChanged.value || app.value?.source !== 'saved')
);

const sourceHint = computed(() => {
  if (isChanged.value || !app.value?.source) return '';
  if (app.value.source === 'saved')
    return t(`${PREFIX}.WHATSAPP_META_APP_SAVED`);
  if (app.value.source === 'token') {
    return t(`${PREFIX}.WHATSAPP_META_APP_FROM_TOKEN`);
  }
  return '';
});

const appName = computed(() =>
  !isChanged.value && app.value?.app_name ? app.value.app_name : ''
);

const tokenAppLabel = computed(() => {
  const tokenApp = app.value?.token_app;
  if (!tokenApp?.id) return '';
  return tokenApp.name ? `${tokenApp.name} (ID ${tokenApp.id})` : tokenApp.id;
});

const save = async () => {
  if (!canSave.value) return;
  isSaving.value = true;
  secretMatches.value = null;
  try {
    const { data } = await InboxHealthAPI.updateMetaApp(props.inboxId, {
      app_id: trimmedAppId.value,
    });
    apply(data);
    secretMatches.value = data.secret_matches ?? null;
    useAlert(t(`${PREFIX}.WHATSAPP_META_APP_SAVE_SUCCESS`));
  } catch (error) {
    const code = error?.response?.data?.error;
    useAlert(
      code === 'invalid_app_id'
        ? t(`${PREFIX}.WHATSAPP_META_APP_INVALID`)
        : t(`${PREFIX}.WHATSAPP_META_APP_SAVE_ERROR`)
    );
  } finally {
    isSaving.value = false;
  }
};

defineExpose({ load, apply });
</script>

<template>
  <div class="flex flex-col gap-2 min-w-0" data-testid="whatsapp-meta-app">
    <div
      class="flex flex-wrap flex-1 gap-2 justify-between items-center whatsapp-settings--content"
    >
      <woot-input
        v-model="appId"
        autocomplete="off"
        data-test-id="whatsapp-meta-app-id-input"
        class="flex-1 basis-56 min-w-0 [&>input]:!mb-0"
        :placeholder="t(`${PREFIX}.WHATSAPP_META_APP_PLACEHOLDER`)"
      />
      <NextButton
        data-testid="whatsapp-meta-app-save"
        :disabled="!canSave"
        :is-loading="isSaving"
        @click="save"
      >
        {{ t(`${PREFIX}.WHATSAPP_META_APP_SAVE`) }}
      </NextButton>
    </div>
    <p
      v-if="trimmedAppId && !isValid"
      class="mb-0 text-label-small text-n-ruby-11 break-words"
      data-testid="whatsapp-meta-app-invalid"
    >
      {{ t(`${PREFIX}.WHATSAPP_META_APP_INVALID`) }}
    </p>
    <p
      v-if="appName || sourceHint"
      class="mb-0 text-label-small text-n-slate-11 break-words"
      data-testid="whatsapp-meta-app-info"
    >
      <span v-if="appName" class="font-medium text-n-slate-12">
        {{ t(`${PREFIX}.WHATSAPP_META_APP_NAME`, { name: appName }) }}
      </span>
      <span v-if="appName && sourceHint" class="mx-1">·</span>
      <span v-if="sourceHint">{{ sourceHint }}</span>
    </p>
    <p
      v-if="loadError"
      class="mb-0 text-label-small text-n-slate-11 break-words"
      data-testid="whatsapp-meta-app-load-error"
    >
      {{ t(`${PREFIX}.WHATSAPP_META_APP_LOAD_ERROR`) }}
    </p>
    <p
      v-if="tokenAppLabel"
      class="mb-0 text-label-small text-n-amber-11 break-words"
      data-testid="whatsapp-meta-app-token-other"
    >
      {{ t(`${PREFIX}.WHATSAPP_META_APP_TOKEN_OTHER`, { app: tokenAppLabel }) }}
    </p>
    <p
      v-if="secretMatches !== null"
      class="mb-0 text-label-small break-words"
      :class="secretMatches ? 'text-n-teal-11' : 'text-n-ruby-11'"
      data-testid="whatsapp-meta-app-secret-result"
    >
      {{
        secretMatches
          ? t(`${PREFIX}.WHATSAPP_META_APP_SECRET_MATCHES`)
          : t(`${PREFIX}.WHATSAPP_META_APP_SECRET_NOT_MATCHES`)
      }}
    </p>
  </div>
</template>
