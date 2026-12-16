<script setup>
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRouter } from 'vue-router';
import { useAlert } from 'dashboard/composables';
import { useAccount } from 'dashboard/composables/useAccount';
import CrmFunnelsAPI from 'dashboard/api/crmFunnels';
import Button from 'dashboard/components-next/button/Button.vue';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import TextArea from 'dashboard/components-next/textarea/TextArea.vue';
import { apiErrorMessage } from '../../composables/useFunnelBoard';
import { ROUTES } from '../../helpers/constants';
import { forgetLastFunnelId } from '../../helpers/funnels';

// Name and description of the funnel, and deleting it.
const props = defineProps({
  funnel: { type: Object, required: true },
});

const emit = defineEmits(['updated']);

const { t } = useI18n();
const router = useRouter();
const { accountId, accountScopedRoute } = useAccount();

const NAME_MAX = 120;
const DESCRIPTION_MAX = 1000;

const name = ref('');
const description = ref('');
const submitted = ref(false);
const isSaving = ref(false);
const saveError = ref('');
const isDeleting = ref(false);
const deleteDialog = ref(null);

const reset = () => {
  name.value = props.funnel.name || '';
  description.value = props.funnel.description || '';
  submitted.value = false;
  saveError.value = '';
};

watch(() => props.funnel.id, reset, { immediate: true });

const nameError = computed(() =>
  submitted.value && !name.value.trim()
    ? t('CRM_FUNNELS.SETTINGS.GENERAL.NAME_REQUIRED')
    : ''
);

const onSubmit = async () => {
  submitted.value = true;
  if (nameError.value) return;
  isSaving.value = true;
  saveError.value = '';
  try {
    const { data } = await CrmFunnelsAPI.update(props.funnel.id, {
      name: name.value.trim(),
      description: description.value.trim(),
    });
    emit('updated', data);
    useAlert(t('CRM_FUNNELS.SETTINGS.GENERAL.SAVED'));
  } catch (error) {
    saveError.value = apiErrorMessage(error, t('CRM_FUNNELS.GENERIC_ERROR'));
  } finally {
    isSaving.value = false;
  }
};

const confirmDelete = async () => {
  isDeleting.value = true;
  try {
    await CrmFunnelsAPI.delete(props.funnel.id);
    forgetLastFunnelId(accountId.value, props.funnel.id);
    deleteDialog.value?.close();
    useAlert(t('CRM_FUNNELS.SETTINGS.DELETE.DELETED'));
    router.push(accountScopedRoute(ROUTES.MANAGE));
  } catch (error) {
    useAlert(apiErrorMessage(error, t('CRM_FUNNELS.GENERIC_ERROR')));
  } finally {
    isDeleting.value = false;
  }
};
</script>

<template>
  <div class="flex flex-col gap-8">
    <form class="flex flex-col gap-5" novalidate @submit.prevent="onSubmit">
      <Input
        id="crm-funnel-settings-name"
        v-model="name"
        :label="t('CRM_FUNNELS.SETTINGS.GENERAL.NAME_LABEL')"
        :message="nameError"
        :message-type="nameError ? 'error' : 'info'"
        :maxlength="NAME_MAX"
        :disabled="isSaving"
      />
      <TextArea
        id="crm-funnel-settings-description"
        v-model="description"
        :label="t('CRM_FUNNELS.SETTINGS.GENERAL.DESCRIPTION_LABEL')"
        :max-length="DESCRIPTION_MAX"
        :disabled="isSaving"
        auto-height
      />
      <p v-if="saveError" role="alert" class="text-sm text-n-ruby-11 mb-0">
        {{ saveError }}
      </p>
      <div>
        <Button
          type="submit"
          :label="t('CRM_FUNNELS.SETTINGS.GENERAL.SAVE')"
          :is-loading="isSaving"
          :disabled="isSaving"
        />
      </div>
    </form>

    <section
      class="flex flex-col gap-3 p-4 border rounded-xl border-n-weak"
      aria-labelledby="crm-funnel-delete-title"
    >
      <h2
        id="crm-funnel-delete-title"
        class="text-sm font-medium text-n-slate-12 mb-0"
      >
        {{ t('CRM_FUNNELS.SETTINGS.DELETE.TITLE') }}
      </h2>
      <p class="text-sm text-n-slate-11 mb-0">
        {{ t('CRM_FUNNELS.SETTINGS.DELETE.DESCRIPTION') }}
      </p>
      <div>
        <Button
          :label="t('CRM_FUNNELS.SETTINGS.DELETE.BUTTON')"
          icon="i-lucide-trash-2"
          size="sm"
          color="slate"
          variant="faded"
          type="button"
          @click="deleteDialog?.open()"
        />
      </div>
    </section>

    <Dialog
      ref="deleteDialog"
      type="edit"
      :title="
        t('CRM_FUNNELS.SETTINGS.DELETE.CONFIRM_TITLE', { name: funnel.name })
      "
      :description="t('CRM_FUNNELS.SETTINGS.DELETE.CONFIRM_DESCRIPTION')"
      :confirm-button-label="t('CRM_FUNNELS.SETTINGS.DELETE.CONFIRM')"
      :cancel-button-label="t('CRM_FUNNELS.CANCEL')"
      :is-loading="isDeleting"
      @confirm="confirmDelete"
    />
  </div>
</template>
