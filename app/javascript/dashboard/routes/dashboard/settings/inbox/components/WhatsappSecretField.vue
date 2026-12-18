<script setup>
import { ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { useMapGetter } from 'dashboard/composables/store';
import Button from 'dashboard/components-next/button/Button.vue';
import InboxesAPI from 'dashboard/api/inboxes';
import { copyTextToClipboard } from 'shared/helpers/clipboard';

// A WhatsApp secret of an inbox (webhook verify token, API key or app secret), hidden like a password.
// The inbox API never sends the value: the eye or Copy fetches it on demand from an administrators-only
// endpoint, which records who revealed it (never the value). The value stays only in this component.
const props = defineProps({
  inboxId: {
    type: [Number, String],
    required: true,
  },
  field: {
    type: String,
    required: true,
  },
  mask: {
    type: String,
    default: '••••••••',
  },
});

const { t } = useI18n();
const secret = ref('');
const isVisible = ref(false);
const isLoading = ref(false);
const getInbox = useMapGetter('inboxes/getInbox');

// The inbox was loaded again, for example because the token was reset in Super Admin: the value fetched
// before can be an old one, so hide it and fetch it again on the next click.
watch(
  () => getInbox.value(props.inboxId),
  () => {
    secret.value = '';
    isVisible.value = false;
  }
);

const fetchSecret = async () => {
  if (secret.value) return secret.value;
  isLoading.value = true;
  try {
    const { data } = await InboxesAPI.getWhatsappSecret(
      props.inboxId,
      props.field
    );
    secret.value = data?.value || '';
  } catch {
    secret.value = '';
  } finally {
    isLoading.value = false;
  }
  if (!secret.value)
    useAlert(t('INBOX_MGMT.SETTINGS_POPUP.SECRET_FIELD.ERROR'));
  return secret.value;
};

const toggleVisible = async () => {
  if (isVisible.value) {
    isVisible.value = false;
    return;
  }
  if (await fetchSecret()) isVisible.value = true;
};

const copySecret = async () => {
  const value = await fetchSecret();
  if (!value) return;
  await copyTextToClipboard(value);
  useAlert(t('INBOX_MGMT.SETTINGS_POPUP.SECRET_FIELD.COPIED'));
};
</script>

<template>
  <div class="flex items-center gap-2 min-w-0 text-left">
    <div class="relative flex-1 min-w-0">
      <input
        :type="isVisible ? 'text' : 'password'"
        :value="isVisible ? secret : ''"
        :placeholder="mask"
        :data-test-id="`whatsapp-secret-${field}`"
        readonly
        autocomplete="off"
        spellcheck="false"
        class="block w-full reset-base !mb-0 rounded-lg border-0 bg-n-alpha-1 py-2 ps-3 pe-10 font-mono text-sm text-n-slate-12 outline outline-1 outline-offset-[-1px] outline-n-weak placeholder:text-n-slate-11"
      />
      <Button
        type="button"
        class="absolute end-1 top-1/2 -translate-y-1/2"
        :icon="isVisible ? 'i-lucide-eye-off' : 'i-lucide-eye'"
        :aria-label="
          isVisible
            ? t('INBOX_MGMT.SETTINGS_POPUP.SECRET_FIELD.HIDE')
            : t('INBOX_MGMT.SETTINGS_POPUP.SECRET_FIELD.SHOW')
        "
        :aria-pressed="isVisible"
        :is-loading="isLoading"
        :disabled="isLoading"
        :data-test-id="`whatsapp-secret-${field}-toggle`"
        slate
        ghost
        sm
        @click="toggleVisible"
      />
    </div>
    <Button
      type="button"
      :label="t('INBOX_MGMT.SETTINGS_POPUP.SECRET_FIELD.COPY')"
      icon="i-lucide-copy"
      variant="outline"
      color="slate"
      size="sm"
      class="flex-shrink-0"
      :disabled="isLoading"
      :data-test-id="`whatsapp-secret-${field}-copy`"
      @click="copySecret"
    />
  </div>
</template>
