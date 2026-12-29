<script setup>
// Removes one profile, or a login that has none. open({ connection, profile }).
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import GoogleBusinessAPI from 'dashboard/api/googleBusiness';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import { useRequest } from '../useRequest';
import Notice from './Notice.vue';

const emit = defineEmits(['removed']);

const { t } = useI18n();
const { busy, error, request } = useRequest(() =>
  t('GOOGLE_BUSINESS.REQUEST_ERROR')
);
const dialog = ref(null);
const target = ref({});

const title = computed(() =>
  target.value.profile
    ? t('GOOGLE_BUSINESS.REMOVE.TITLE', { name: target.value.profile.title })
    : t('GOOGLE_BUSINESS.REMOVE.LOGIN_TITLE')
);
const description = computed(() =>
  target.value.profile
    ? t('GOOGLE_BUSINESS.REMOVE.DESCRIPTION')
    : t('GOOGLE_BUSINESS.REMOVE.LOGIN_DESCRIPTION')
);
const loginNote = computed(() => {
  const { profile, connection } = target.value;
  if (!profile) return '';
  return connection.profiles.length > 1
    ? t('GOOGLE_BUSINESS.REMOVE.LOGIN_STAYS')
    : t('GOOGLE_BUSINESS.REMOVE.LAST_PROFILE');
});

const open = value => {
  target.value = value;
  error.value = '';
  dialog.value?.open();
};

const remove = async () => {
  const { profile, connection } = target.value;
  const worked = await request('remove', async () => {
    const { data } = profile
      ? await GoogleBusinessAPI.removeProfile(profile.id)
      : await GoogleBusinessAPI.removeLogin(connection.id);
    emit('removed', data);
    useAlert(
      profile
        ? t('GOOGLE_BUSINESS.REMOVE.DONE')
        : t('GOOGLE_BUSINESS.REMOVE.LOGIN_DONE')
    );
  });
  if (worked) dialog.value?.close();
};

defineExpose({ open });
</script>

<template>
  <Dialog
    ref="dialog"
    type="alert"
    :title="title"
    :description="description"
    :confirm-button-label="t('GOOGLE_BUSINESS.REMOVE.ACTION')"
    :is-loading="busy === 'remove'"
    @confirm="remove"
  >
    <p
      v-if="loginNote"
      class="mb-0 break-words text-body-main text-n-slate-11"
      data-testid="google-business-remove-login"
    >
      {{ loginNote }}
    </p>
    <Notice v-if="error" tone="ruby" data-testid="google-business-remove-error">
      {{ error }}
    </Notice>
  </Dialog>
</template>
